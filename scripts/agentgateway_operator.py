#!/usr/bin/env python3
"""Use the existing foundation operator identities without persisting credentials."""
import argparse
import json
import os
from pathlib import Path
import subprocess

MANAGEMENT_ACCOUNT = "329930151578"
PRODUCTION_ACCOUNT = "838547582458"
MEMBER_ROLE = f"arn:aws:iam::{PRODUCTION_ACCOUNT}:role/OrganizationAccountAccessRole"
DEPLOY_ROLE = f"arn:aws:iam::{PRODUCTION_ACCOUNT}:role/agentgateway-production-deploy"
GCP_ACCOUNT = "unidevidp@gmail.com"
STATE_BUCKET = f"tesserix-tfstate-{MANAGEMENT_ACCOUNT}"


def query(command, env=None):
    try:
        result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=25, check=False)
        return json.loads(result.stdout) if result.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return None


def private_text(command):
    result = subprocess.run(command, capture_output=True, text=True, timeout=25, check=False)
    if result.returncode or not result.stdout.strip():
        raise RuntimeError("The selected existing operator credential source is unavailable")
    return result.stdout.strip()


def role_chain(identity, mode):
    if not identity:
        return None
    account, arn = identity.get("Account"), identity.get("Arn", "")
    if arn.endswith(":root"):
        return None
    if mode == "foundation" and account == MANAGEMENT_ACCOUNT:
        return [MEMBER_ROLE, DEPLOY_ROLE]
    if mode == "member" and account == PRODUCTION_ACCOUNT and ":assumed-role/OrganizationAccountAccessRole/" in arn:
        return [DEPLOY_ROLE]
    if mode == "direct" and account == PRODUCTION_ACCOUNT and ":assumed-role/agentgateway-production-deploy/" in arn:
        return []
    return None


def profile_environment(profile, base=None):
    env = dict(os.environ if base is None else base)
    for key in ["AWS_DEFAULT_PROFILE", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_SESSION_TOKEN", "AWS_SECURITY_TOKEN", "AWS_ROLE_ARN", "AWS_WEB_IDENTITY_TOKEN_FILE", "TF_LOG", "TF_LOG_CORE", "TF_LOG_PROVIDER", "TF_LOG_PATH"]:
        env.pop(key, None)
    env["AWS_PROFILE"] = profile
    return env


def assume_chain(profile, roles, run=query):
    env = None
    for role in roles:
        command = ["aws", "--region", "ap-south-1"] + (["--profile", profile] if env is None else []) + ["sts", "assume-role", "--role-arn", role, "--role-session-name", "agentgateway-preflight"]
        response = run(command) if env is None else run(command, env=env)
        credentials = (response or {}).get("Credentials", {})
        if not all(credentials.get(key) for key in ["AccessKeyId", "SecretAccessKey", "SessionToken"]):
            return None
        env = profile_environment(profile)
        env.pop("AWS_PROFILE", None)
        env.update(AWS_ACCESS_KEY_ID=credentials["AccessKeyId"], AWS_SECRET_ACCESS_KEY=credentials["SecretAccessKey"], AWS_SESSION_TOKEN=credentials["SessionToken"])
    return env


def operator_environment(stack, profile, mode, gcp_account=GCP_ACCOUNT, read=query, capture=private_text, base=None):
    identity = read(["aws", "--profile", profile, "--region", "ap-south-1", "sts", "get-caller-identity"])
    if role_chain(identity, mode) is None or (stack == "bootstrap" and mode == "direct"):
        raise RuntimeError("The AWS profile does not match the selected foundation/member/deployment identity")
    env = profile_environment(profile, base)
    if stack != "gcp":
        env["TF_VAR_deployment_auth_mode"] = mode
    if stack == "gcp":
        env.pop("GOOGLE_APPLICATION_CREDENTIALS", None)
        env.pop("GOOGLE_CREDENTIALS", None)
        env["GOOGLE_OAUTH_ACCESS_TOKEN"] = capture(["gcloud", "auth", "print-access-token", f"--account={gcp_account}"])
    if stack == "dns" and not env.get("CLOUDFLARE_API_TOKEN"):
        env["CLOUDFLARE_API_TOKEN"] = capture(["gcloud", "secrets", "versions", "access", "latest", "--secret=prod-cloudflare-api-token", "--project=tesseracthub-480811", f"--account={gcp_account}"])
    return env


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stack", choices=["gateway", "bootstrap", "gcp", "dns"], required=True)
    parser.add_argument("--profile", required=True)
    parser.add_argument("--auth-mode", choices=["foundation", "member", "direct"], default="foundation")
    parser.add_argument("--gcp-account", default=GCP_ACCOUNT)
    parser.add_argument("terraform_args", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    arguments = args.terraform_args[1:] if args.terraform_args[:1] == ["--"] else args.terraform_args
    if not arguments:
        parser.error("Provide a Terraform command after --")
    try:
        env = operator_environment(args.stack, args.profile, args.auth_mode, args.gcp_account)
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"{error}\n" if isinstance(error, RuntimeError) else "Operator authentication could not be verified\n")
    path = Path(__file__).resolve().parent.parent / "shared" / "agentgateway"
    if args.stack != "gateway":
        path /= args.stack
    raise SystemExit(subprocess.run(["terraform", f"-chdir={path}", *arguments], env=env, check=False).returncode)


if __name__ == "__main__":
    main()

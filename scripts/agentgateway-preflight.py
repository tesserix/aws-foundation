#!/usr/bin/env python3
"""Read-only readiness checks. Never print credential material or raw CLI errors."""
import argparse
import json
import sys
from agentgateway_operator import query, role_chain, assume_chain, GCP_ACCOUNT, STATE_BUCKET, MANAGEMENT_ACCOUNT


def inspect(profile, run=query, gcp_account=GCP_ACCOUNT, auth_mode="foundation"):
    aws = ["aws", "--profile", profile, "--region", "ap-south-1"]
    identity = run(aws + ["sts", "get-caller-identity"])
    checks = {"aws_production_identity": bool(identity and identity.get("Account") == "838547582458")}
    roles = role_chain(identity, auth_mode)
    checks["approved_source_identity"] = roles is not None
    env = assume_chain(profile, roles, run) if roles else None
    def target_query(command):
        return run(command, env=env) if env is not None else run(command)
    target = run(["aws", "--region", "ap-south-1", "sts", "get-caller-identity"], env=env) if env is not None else identity
    checks["dedicated_deployment_role"] = bool(roles is not None and (not roles or env is not None) and target and target.get("Account") == "838547582458" and ":assumed-role/agentgateway-production-deploy/" in target.get("Arn", ""))
    checks["aws_production_identity"] = bool(target and target.get("Account") == "838547582458")
    target_aws = ["aws", "--region", "ap-southeast-2"] + (["--profile", profile] if env is None else [])
    checks["sydney_gateway_read_access"] = checks["dedicated_deployment_role"] and target_query(target_aws + ["bedrock-agentcore-control", "list-gateways", "--max-results", "1"]) is not None
    checks["foundation_state_bucket_read"] = checks["approved_source_identity"] and run(aws + ["s3api", "get-bucket-location", "--bucket", STATE_BUCKET, "--expected-bucket-owner", MANAGEMENT_ACCOUNT]) is not None
    project = run(["gcloud", "projects", "describe", "tesseracthub-480811", f"--account={gcp_account}", "--format=json(projectId,projectNumber)"])
    checks["gcp_project_read_access"] = bool(project and project.get("projectId") == "tesseracthub-480811")
    checks["gcp_federation_read_access"] = checks["gcp_project_read_access"] and run(["gcloud", "iam", "workload-identity-pools", "list", "--location=global", "--project=tesseracthub-480811", f"--account={gcp_account}", "--format=json(name)"]) is not None
    return {"account": "838547582458", "aws_region": "ap-southeast-2", "gcp_project": "tesseracthub-480811", "gcp_account": gcp_account, "auth_mode": auth_mode, "vertex_location": "australia-southeast1", "checks": checks, "ready_for_authenticated_plan": all(checks.values()), "production_approval": "required separately for the reviewed plans"}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", required=True)
    parser.add_argument("--gcp-account", default=GCP_ACCOUNT)
    parser.add_argument("--auth-mode", choices=["foundation", "member", "direct"], default="foundation")
    args = parser.parse_args()
    report = inspect(args.profile, gcp_account=args.gcp_account, auth_mode=args.auth_mode)
    print(json.dumps(report, indent=2))
    sys.exit(0 if report["ready_for_authenticated_plan"] else 1)

"""Seed only the new API's empty Platform secret. Never print or replace credentials."""
import json
import sys

import boto3

STACKS = {"production": "tesserix-roamie-api-client", "development": "tesserix-kora-api-client-development"}
PRODUCTS = {"production": "roamie", "development": "kora"}


def main(stage="production"):
    session = boto3.Session(region_name="ap-south-1")
    if session.client("sts").get_caller_identity()["Account"] != "916521377677":
        raise SystemExit("Platform account required")
    cf = session.client("cloudformation")
    stack = STACKS[stage]
    resources = {
        row["LogicalResourceId"]: row["PhysicalResourceId"]
        for row in cf.describe_stack_resources(StackName=stack)["StackResources"]
    }
    cognito = session.client("cognito-idp")
    client = cognito.describe_user_pool_client(
        UserPoolId="ap-south-1_aOLumCLlG", ClientId=resources["ApiClient"]
    )["UserPoolClient"]
    name = f"{PRODUCTS[stage]}-api-{stage}"
    if (client["ClientName"] != name or client["AllowedOAuthScopes"] != ["agentgateway/invoke"]
            or client["AllowedOAuthFlows"] != ["client_credentials"]):
        raise SystemExit("Unexpected application client")
    store = session.client("secretsmanager")
    secret = store.describe_secret(SecretId=resources["Credential"])
    if secret["Name"] != f"platform/agents/{stage}/" + name:
        raise SystemExit("Unexpected secret")
    desired = {"client_id": client["ClientId"], "client_secret": client["ClientSecret"]}
    if not secret.get("VersionIdsToStages"):
        store.put_secret_value(SecretId=secret["ARN"], SecretString=json.dumps(desired))
    stored = json.loads(store.get_secret_value(SecretId=secret["ARN"])["SecretString"])
    if stored != desired:
        raise SystemExit("Existing credential differs. No rotation performed.")
    print(f"Verified {stage} API machine credential")


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["development"]):
        raise SystemExit("Usage: initialize_api.py [development]")
    main(*sys.argv[1:])

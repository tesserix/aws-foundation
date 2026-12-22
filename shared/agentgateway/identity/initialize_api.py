"""Seed only the new API's empty Platform secret. Never print or replace credentials."""
import json

import boto3


def main():
    session = boto3.Session(region_name="ap-south-1")
    if session.client("sts").get_caller_identity()["Account"] != "916521377677":
        raise SystemExit("Platform account required")
    cf = session.client("cloudformation")
    stack = "tesserix-roamie-api-client"
    resources = {
        row["LogicalResourceId"]: row["PhysicalResourceId"]
        for row in cf.describe_stack_resources(StackName=stack)["StackResources"]
    }
    cognito = session.client("cognito-idp")
    client = cognito.describe_user_pool_client(
        UserPoolId="ap-south-1_aOLumCLlG", ClientId=resources["ApiClient"]
    )["UserPoolClient"]
    name = "roamie-api-production"
    if (client["ClientName"] != name or client["AllowedOAuthScopes"] != ["agentgateway/invoke"]
            or client["AllowedOAuthFlows"] != ["client_credentials"]):
        raise SystemExit("Unexpected application client")
    store = session.client("secretsmanager")
    secret = store.describe_secret(SecretId=resources["Credential"])
    if secret["Name"] != "platform/agents/production/" + name:
        raise SystemExit("Unexpected secret")
    desired = {"client_id": client["ClientId"], "client_secret": client["ClientSecret"]}
    if not secret.get("VersionIdsToStages"):
        store.put_secret_value(SecretId=secret["ARN"], SecretString=json.dumps(desired))
    stored = json.loads(store.get_secret_value(SecretId=secret["ARN"])["SecretString"])
    if stored != desired:
        raise SystemExit("Existing credential differs. No rotation performed.")
    print("Verified production API machine credential")


if __name__ == "__main__":
    main()

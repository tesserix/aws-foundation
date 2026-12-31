"""Render the Platform Roamie machine clients. Never export secrets."""
import json
import sys

POOL = "ap-south-1_aOLumCLlG"
AGENTS = (
    "trip-manager", "trip-planner", "entry-guidance", "weather", "food",
    "routes", "activities", "shopping", "memories", "currency-exchange",
)


def template():
    resources = {}
    for agent in AGENTS:
        resources["Roamie" + agent.title().replace("-", "")] = {
            "Type": "AWS::Cognito::UserPoolClient",
            "Properties": {
                "UserPoolId": POOL,
                "ClientName": "roamie-" + agent,
                "GenerateSecret": True,
                "ExplicitAuthFlows": ["ALLOW_REFRESH_TOKEN_AUTH"],
                "AllowedOAuthFlowsUserPoolClient": True,
                "AllowedOAuthFlows": ["client_credentials"],
                "AllowedOAuthScopes": ["agentgateway/invoke"],
                "AccessTokenValidity": 30,
                "TokenValidityUnits": {"AccessToken": "minutes"},
            },
        }
    return {"Resources": resources}


# Stage -> (account, product name). Production keeps its pre-rename names until its migration.
API_STAGES = {"production": ("838547582458", "roamie"), "development": ("737498657979", "kora")}


def api_template(stage="production"):
    # Separate lifecycle from the ten existing specialist clients.
    account, product = API_STAGES[stage]
    props = dict(template()["Resources"]["RoamieTripManager"]["Properties"])
    props["ClientName"] = f"{product}-api-{stage}"
    trust = {
        "Effect": "Allow", "Action": "sts:AssumeRole",
        "Principal": {"AWS": f"arn:aws:iam::{account}:root"},
        "Condition": {"ArnEquals": {
            "aws:PrincipalArn": f"arn:aws:iam::{account}:role/{product}-{stage}-api"
        }},
    }
    read = {
        "Effect": "Allow", "Action": "secretsmanager:GetSecretValue",
        "Resource": {"Ref": "Credential"},
    }
    return {"Resources": {
        "ApiClient": {"Type": "AWS::Cognito::UserPoolClient", "Properties": props},
        "Credential": {
            "Type": "AWS::SecretsManager::Secret",
            "DeletionPolicy": "Retain", "UpdateReplacePolicy": "Retain",
            "Properties": {"Name": f"platform/agents/{stage}/{product}-api-{stage}"},
        },
        "Reader": {"Type": "AWS::IAM::Role", "Properties": {
            "RoleName": f"{product}-{stage}-gateway-reader",
            "AssumeRolePolicyDocument": {"Version": "2012-10-17", "Statement": [trust]},
            "Policies": [{"PolicyName": "ReadGatewayCredential", "PolicyDocument": {
                "Version": "2012-10-17", "Statement": [read],
            }}],
        }},
    }}


if __name__ == "__main__":
    flags = {"--production-api": "production", "--development-api": "development"}
    if sys.argv[1:] and (len(sys.argv) != 2 or sys.argv[1] not in flags):
        raise SystemExit("Use --production-api, --development-api or omit for the specialist stack")
    print(json.dumps(api_template(flags[sys.argv[1]]) if sys.argv[1:] else template()))

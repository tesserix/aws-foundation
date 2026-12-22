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


def api_template():
    # Separate lifecycle from the ten existing specialist clients.
    props = dict(template()["Resources"]["RoamieTripManager"]["Properties"])
    props["ClientName"] = "roamie-api-production"
    trust = {
        "Effect": "Allow", "Action": "sts:AssumeRole",
        "Principal": {"AWS": "arn:aws:iam::838547582458:root"},
        "Condition": {"ArnEquals": {
            "aws:PrincipalArn": "arn:aws:iam::838547582458:role/roamie-production-api"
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
            "Properties": {"Name": "platform/agents/production/roamie-api-production"},
        },
        "Reader": {"Type": "AWS::IAM::Role", "Properties": {
            "RoleName": "roamie-production-gateway-reader",
            "AssumeRolePolicyDocument": {"Version": "2012-10-17", "Statement": [trust]},
            "Policies": [{"PolicyName": "ReadGatewayCredential", "PolicyDocument": {
                "Version": "2012-10-17", "Statement": [read],
            }}],
        }},
    }}


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--production-api"]):
        raise SystemExit("Use --production-api or omit for the specialist stack")
    print(json.dumps(api_template() if sys.argv[1:] else template()))

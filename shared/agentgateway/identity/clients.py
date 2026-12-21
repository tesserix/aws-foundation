"""Render the Platform Roamie machine clients. Never export secrets."""
import json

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


if __name__ == "__main__":
    print(json.dumps(template()))

import unittest
from clients import template

class Clients(unittest.TestCase):
    def test_production_api_scope(self):
        from clients import api_template
        resources = api_template()["Resources"]
        client = resources["ApiClient"]["Properties"]
        self.assertEqual(client["ClientName"], "roamie-api-production")
        self.assertEqual(client["AllowedOAuthScopes"], ["agentgateway/invoke"])
        self.assertEqual(client["AllowedOAuthFlows"], ["client_credentials"])
        role = resources["Reader"]["Properties"]
        trust = role["AssumeRolePolicyDocument"]["Statement"][0]
        self.assertEqual(trust["Condition"]["ArnEquals"]["aws:PrincipalArn"],
                         "arn:aws:iam::838547582458:role/roamie-production-api")
        self.assertEqual(role["Policies"][0]["PolicyDocument"]["Statement"], [{
            "Effect": "Allow", "Action": "secretsmanager:GetSecretValue",
            "Resource": {"Ref": "Credential"}}])

    def test_only_gateway_clients(self):
        resources = template()["Resources"]
        self.assertEqual(len(resources),10)
        names = set()
        for resource in resources.values():
            props = resource["Properties"]
            names.add(props["ClientName"])
            self.assertEqual(props["AllowedOAuthFlows"],["client_credentials"])
            self.assertEqual(props["AllowedOAuthScopes"],["agentgateway/invoke"])
            self.assertTrue(props["GenerateSecret"])
            self.assertNotIn("CallbackURLs",props)
        self.assertEqual(len(names),10)
        self.assertIn("roamie-trip-manager",names)

if __name__ == "__main__":
    unittest.main()

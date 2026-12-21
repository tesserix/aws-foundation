import unittest
from clients import template

class Clients(unittest.TestCase):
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

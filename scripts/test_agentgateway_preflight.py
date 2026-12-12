import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("preflight", Path(__file__).with_name("agentgateway-preflight.py"))
preflight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preflight)


class PreflightTests(unittest.TestCase):
    def test_foreign_account_never_checks_gateway_access(self):
        calls = []
        def run(command):
            calls.append(command)
            return {"Account": "000000000000"} if "sts" in command else None
        result = preflight.inspect("synthetic", run)
        self.assertFalse(result["ready_for_authenticated_plan"])
        self.assertFalse(any("bedrock-agentcore-control" in c for c in calls))

    def test_read_only_credentials_do_not_count_as_deployment_readiness(self):
        def run(command):
            if "sts" in command:
                return {"Account": "838547582458", "Arn": "arn:aws:sts::838547582458:assumed-role/ReadOnly/synthetic"}
            if "describe" in command:
                return {"projectId": "tesseracthub-480811"}
            return []
        result = preflight.inspect("synthetic", run)
        self.assertFalse(result["checks"]["dedicated_deployment_role"])
        self.assertFalse(result["ready_for_authenticated_plan"])

    def test_uses_the_existing_gcp_operator_identity_explicitly(self):
        calls = []
        def run(command, **kwargs):
            calls.append(command)
            if "sts" in command:
                return {"Account": "838547582458", "Arn": "arn:aws:sts::838547582458:assumed-role/ReadOnly/synthetic"}
            if "describe" in command:
                return {"projectId": "tesseracthub-480811"}
            return []
        preflight.inspect("synthetic", run)
        gcp = [command for command in calls if command[0] == "gcloud"]
        self.assertTrue(gcp)
        self.assertTrue(all("--account=unidevidp@gmail.com" in command for command in gcp))

    def test_management_session_chains_through_existing_member_role_before_gateway_role(self):
        calls = []
        def run(command, **kwargs):
            calls.append((command, kwargs))
            if "get-caller-identity" in command:
                if "--profile" in command:
                    return {"Account": "329930151578", "Arn": "arn:aws:sts::329930151578:assumed-role/SyntheticManagement/synthetic"}
                return {"Account": "838547582458", "Arn": "arn:aws:sts::838547582458:assumed-role/agentgateway-production-deploy/synthetic"}
            if "assume-role" in command:
                return {"Credentials": {"AccessKeyId": "synthetic", "SecretAccessKey": "synthetic", "SessionToken": "synthetic"}}
            if "describe" in command:
                return {"projectId": "tesseracthub-480811"}
            return {}
        result = preflight.inspect("synthetic-management", run)
        roles = [command[command.index("--role-arn") + 1] for command, _ in calls if "assume-role" in command]
        self.assertEqual(roles, ["arn:aws:iam::838547582458:role/OrganizationAccountAccessRole", "arn:aws:iam::838547582458:role/agentgateway-production-deploy"])
        self.assertTrue(result["checks"]["dedicated_deployment_role"])
        self.assertNotIn("SecretAccessKey", str(result))


if __name__ == "__main__":
    unittest.main()

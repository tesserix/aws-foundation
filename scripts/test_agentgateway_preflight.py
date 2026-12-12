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


if __name__ == "__main__":
    unittest.main()

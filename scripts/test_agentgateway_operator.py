import unittest
import agentgateway_operator as operator


class OperatorTests(unittest.TestCase):
    def test_root_is_never_an_accepted_foundation_operator(self):
        self.assertIsNone(operator.role_chain({"Account": operator.MANAGEMENT_ACCOUNT, "Arn": "arn:aws:iam::329930151578:root"}, "foundation"))

    def test_read_only_member_cannot_load_credentials_or_start_gateway(self):
        with self.assertRaisesRegex(RuntimeError, "does not match"):
            operator.operator_environment("gateway", "synthetic", "member", read=lambda command: {"Account": operator.PLATFORM_ACCOUNT, "Arn": "arn:aws:sts::916521377677:assumed-role/ReadOnly/synthetic"}, capture=lambda command: self.fail("must not load secrets"))

    def test_gcp_uses_existing_identity_and_only_passes_token_in_child_environment(self):
        commands = []
        def capture(command):
            commands.append(command)
            return "synthetic-short-lived-token"
        env = operator.operator_environment("gcp", "synthetic-management", "foundation", read=lambda command: {"Account": operator.MANAGEMENT_ACCOUNT}, capture=capture, base={"AWS_ACCESS_KEY_ID": "stale", "AWS_SECRET_ACCESS_KEY": "stale", "AWS_DEFAULT_PROFILE": "stale", "TF_LOG": "TRACE"})
        self.assertEqual(commands, [["gcloud", "auth", "print-access-token", "--account=unidevidp@gmail.com"]])
        self.assertEqual(env["GOOGLE_OAUTH_ACCESS_TOKEN"], "synthetic-short-lived-token")
        self.assertEqual(env["AWS_PROFILE"], "synthetic-management")
        self.assertNotIn("AWS_ACCESS_KEY_ID", env)
        self.assertNotIn("AWS_DEFAULT_PROFILE", env)
        self.assertNotIn("TF_LOG", env)
        self.assertNotIn("synthetic-short-lived-token", str(commands))

    def test_no_legacy_dns_or_agentcore_delivery(self):
        for stack in ("dns", "bootstrap", "organization"):
            with self.assertRaises(RuntimeError):
                operator.operator_environment(stack, "synthetic", "foundation",
                    read=lambda command: {"Account": operator.MANAGEMENT_ACCOUNT},
                    capture=lambda command: self.fail("must not load secrets"))

    def test_direct_mode_never_assumes_a_role_twice(self):
        identity = {"Account": operator.PLATFORM_ACCOUNT, "Arn": "arn:aws:sts::916521377677:assumed-role/agentgateway-platform-deploy/synthetic"}
        self.assertEqual(operator.role_chain(identity, "direct"), [])
        self.assertIsNone(operator.role_chain(identity, "foundation"))


if __name__ == "__main__":
    unittest.main()

class PlatformStateTests(unittest.TestCase):
    def test_new_stacks_share_only_the_platform_state_bucket(self):
        from pathlib import Path
        root = Path(__file__).resolve().parents[1]
        self.assertEqual(operator.STATE_BUCKET, "tesserix-agent-state-916521377677")
        for path in ("solo/versions.tf", "gcp/main.tf"):
            source = (root / "shared/agentgateway" / path).read_text()
            self.assertIn('expected_bucket_owner = "916521377677"', source)
            self.assertIn('allowed_account_ids   = ["916521377677"]', source)
        workflow = (root / ".github/workflows/agentgateway-deploy.yml").read_text()
        self.assertEqual(workflow.count("bucket=" + operator.STATE_BUCKET), 2)

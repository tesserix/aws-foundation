import unittest
import agentgateway_operator as operator


class OperatorTests(unittest.TestCase):
    def test_root_is_never_an_accepted_foundation_operator(self):
        self.assertIsNone(operator.role_chain({"Account": operator.MANAGEMENT_ACCOUNT, "Arn": "arn:aws:iam::329930151578:root"}, "foundation"))

    def test_read_only_member_cannot_load_credentials_or_start_bootstrap(self):
        with self.assertRaisesRegex(RuntimeError, "does not match"):
            operator.operator_environment("bootstrap", "synthetic", "member", read=lambda command: {"Account": operator.PRODUCTION_ACCOUNT, "Arn": "arn:aws:sts::838547582458:assumed-role/ReadOnly/synthetic"}, capture=lambda command: self.fail("must not load secrets"))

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

    def test_dns_reuses_supplied_cloudflare_credential_without_reading_another_source(self):
        env = operator.operator_environment("dns", "synthetic-management", "foundation", read=lambda command: {"Account": operator.MANAGEMENT_ACCOUNT}, capture=lambda command: self.fail("already supplied"), base={"CLOUDFLARE_API_TOKEN": "synthetic-dns-token"})
        self.assertEqual(env["CLOUDFLARE_API_TOKEN"], "synthetic-dns-token")
        self.assertEqual(env["TF_VAR_deployment_auth_mode"], "foundation")

    def test_direct_mode_never_assumes_a_role_twice(self):
        identity = {"Account": operator.PRODUCTION_ACCOUNT, "Arn": "arn:aws:sts::838547582458:assumed-role/agentgateway-production-deploy/synthetic"}
        self.assertEqual(operator.role_chain(identity, "direct"), [])
        self.assertIsNone(operator.role_chain(identity, "foundation"))


if __name__ == "__main__":
    unittest.main()

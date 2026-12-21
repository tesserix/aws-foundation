import importlib.util
import json
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('delivery', Path(__file__).with_name('agentgateway_delivery.py'))
delivery = importlib.util.module_from_spec(spec)
spec.loader.exec_module(delivery)


class DeliveryTests(unittest.TestCase):
    def test_apply_requires_exact_stack_and_commit_authorization(self):
        with self.assertRaises(ValueError):
            delivery.authorize('gateway', 'a' * 40, 'yes')
        delivery.authorize('gateway', 'a' * 40, 'gateway ' + 'a' * 40)

    def test_unknown_stack_and_non_main_source_fail_closed(self):
        with self.assertRaises(ValueError):
            delivery.configuration('../org', 'refs/heads/main', '{}', '{}')
        with self.assertRaises(ValueError):
            delivery.configuration('gateway', 'refs/heads/feature', '{}', '{}')

    def test_configuration_uses_explicit_role_and_direct_auth(self):
        config, role = delivery.configuration('gateway', 'refs/heads/main',
            '{"gateway": {"vertex_model": "google/gemini-3.5-flash-lite"}}',
            '{"gateway": "arn:aws:iam::916521377677:role/gateway-plan"}')
        self.assertEqual(config, {'vertex_model': 'google/gemini-3.5-flash-lite', 'deployment_auth_mode': 'direct'})
        self.assertEqual(role, 'arn:aws:iam::916521377677:role/gateway-plan')

    def test_missing_configuration_names_only_the_missing_variable(self):
        with self.assertRaisesRegex(ValueError, 'AGENTGATEWAY_CONFIG.*gcp'):
            delivery.configuration('gcp', 'refs/heads/main', '', '{}')

    def test_missing_role_names_the_stack_and_target_account(self):
        with self.assertRaisesRegex(ValueError, 'AGENTGATEWAY_ROLES.*gcp.*916521377677'):
            delivery.configuration('gcp', 'refs/heads/main', '{"gcp":{}}', '')

    def test_configuration_failure_is_actionable_without_exposing_values(self):
        import os
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            summary = Path(tmp) / 'summary.md'
            result = subprocess.run(['python3', str(Path(__file__).with_name('agentgateway_delivery.py')), 'configure'],
                env={**os.environ, 'STACK': 'gcp', 'GITHUB_SHA': 'a' * 40, 'GITHUB_RUN_ID': '123',
                     'GITHUB_REF': 'refs/heads/main', 'CONFIG': '{"gcp":{"not_a_real_secret":"withheld-synthetic-value"}}',
                     'ROLES': '', 'GITHUB_STEP_SUMMARY': str(summary)}, text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('AGENTGATEWAY_ROLES', result.stderr)
            self.assertNotIn('withheld-synthetic-value', result.stderr)
            self.assertIn('gcp', summary.read_text())
            self.assertNotIn('withheld-synthetic-value', summary.read_text())

    def test_missing_or_wrong_account_role_is_rejected(self):
        for roles in ['{}', '{"gateway":"arn:aws:iam::737498657979:role/admin"}']:
            with self.assertRaises(ValueError):
                delivery.configuration('gateway', 'refs/heads/main', '{"gateway":{}}', roles)

    def test_only_platform_and_federation_stacks(self):
        self.assertEqual(delivery.STACKS, {'gateway':'shared/agentgateway/solo','gcp':'shared/agentgateway/gcp'})
        for account in ['737498657979','838547582458','329930151578']:
            for stack in delivery.STACKS:
                with self.assertRaises(ValueError):
                    delivery.configuration(stack, 'refs/heads/main', json.dumps({stack:{}}),
                        json.dumps({stack:f'arn:aws:iam::{account}:role/gateway-plan'}))

    def test_apply_rejects_missing_reviewers_or_wrong_branch_protection(self):
        for protection in [{}, {'protection_rules': [{'type': 'required_reviewers', 'reviewers': []}]}]:
            with self.assertRaises(ValueError):
                delivery.protected_environment(protection, {'branch_policies': [{'name': 'main'}]})
        protection = {'protection_rules': [{'type': 'required_reviewers', 'reviewers': [{'reviewer': {'id': 5081358}}]}],
                      'deployment_branch_policy': {'custom_branch_policies': True}}
        delivery.protected_environment(protection, {'branch_policies': [{'name': 'main', 'type': 'branch'}]})
        with self.assertRaises(ValueError):
            delivery.protected_environment(protection, {'branch_policies': [{'name': '*'}]})

    def test_summary_never_includes_resource_values(self):
        result = delivery.summarize({'resource_changes': [{'address': 'aws_iam_role.gateway',
            'change': {'actions': ['delete', 'create'], 'before': {'password': 'secret'}}}]})
        self.assertIn('delete → create', result)
        self.assertNotIn('secret', result)

    def test_manifest_rejects_other_run_commit_or_changed_plan(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'plan.tfplan').write_bytes(b'plan')
            delivery.seal(root, 'gateway', 'a' * 40, '123')
            delivery.verify(root, 'gateway', 'a' * 40, '123')
            for args in [('gcp', 'a' * 40, '123'), ('gateway', 'b' * 40, '123'), ('gateway', 'a' * 40, '124')]:
                with self.assertRaises(ValueError):
                    delivery.verify(root, *args)
            (root / 'plan.tfplan').write_bytes(b'changed')
            with self.assertRaises(ValueError):
                delivery.verify(root, 'gateway', 'a' * 40, '123')

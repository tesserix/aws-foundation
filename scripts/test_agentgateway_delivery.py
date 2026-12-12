import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('delivery', Path(__file__).with_name('agentgateway_delivery.py'))
delivery = importlib.util.module_from_spec(spec)
spec.loader.exec_module(delivery)


class DeliveryTests(unittest.TestCase):
    def test_apply_requires_exact_stack_and_commit_authorization(self):
        with self.assertRaises(ValueError):
            delivery.authorize('organization', 'a' * 40, 'yes')
        delivery.authorize('organization', 'a' * 40, 'organization ' + 'a' * 40)

    def test_unknown_stack_and_non_main_source_fail_closed(self):
        with self.assertRaises(ValueError):
            delivery.configuration('../org', 'refs/heads/main', '{}', '{}')
        with self.assertRaises(ValueError):
            delivery.configuration('gateway', 'refs/heads/feature', '{}', '{}')

    def test_configuration_uses_explicit_role_and_direct_auth(self):
        config, role = delivery.configuration('gateway', 'refs/heads/main',
            '{"gateway": {"require_vertex": true}}',
            '{"gateway": "arn:aws:iam::838547582458:role/gateway-plan"}')
        self.assertEqual(config, {'require_vertex': True, 'deployment_auth_mode': 'direct'})
        self.assertEqual(role, 'arn:aws:iam::838547582458:role/gateway-plan')

    def test_missing_or_wrong_account_role_is_rejected(self):
        for roles in ['{}', '{"gateway":"arn:aws:iam::737498657979:role/admin"}']:
            with self.assertRaises(ValueError):
                delivery.configuration('gateway', 'refs/heads/main', '{"gateway":{}}', roles)

    def test_bootstrap_uses_existing_member_identity(self):
        config, _ = delivery.configuration('bootstrap', 'refs/heads/main',
            '{"bootstrap":{}}', '{"bootstrap":"arn:aws:iam::838547582458:role/foundation-bootstrap"}')
        self.assertEqual(config['deployment_auth_mode'], 'member')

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

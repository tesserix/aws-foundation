import unittest
from datetime import datetime, timezone
from unittest.mock import Mock

from runtime import run, SERVICES


class TestControl(unittest.TestCase):
    def setUp(self):
        self.ecs = Mock()
        self.ecs.describe_services.return_value = {"services": [
            dict(serviceName=n, status="ACTIVE", desiredCount=2, runningCount=2,
                 pendingCount=0, deployments=[dict(rolloutState="COMPLETED")])
            for n in SERVICES]}

    def test_manual_start_stop_status(self):
        self.assertTrue(run("status", self.ecs)["stable"])
        run("start", self.ecs)
        self.ecs.update_service.assert_not_called()
        run("stop", self.ecs)
        self.assertEqual(len(self.ecs.update_service.call_args_list), 2)
        for call in self.ecs.update_service.call_args_list:
            self.assertEqual(call.kwargs["desiredCount"], 0)
            self.assertIn(call.kwargs["service"], ["agentgateway-mumbai", "agentic-registry"])
        self.ecs.update_service.reset_mock()
        for item in self.ecs.describe_services.return_value["services"]:
            item.update(desiredCount=0, runningCount=0)
        run("stop", self.ecs)
        self.ecs.update_service.assert_not_called()
        run("start", self.ecs)
        self.assertEqual([c.kwargs["desiredCount"] for c in self.ecs.update_service.call_args_list],[2,2])

    def test_summer_winter_and_late_delivery(self):
        for month, hour in [(1,12), (7,13)]:
            self.ecs.update_service.reset_mock()
            run("nightly", self.ecs, datetime(2026,month,5,hour,0,tzinfo=timezone.utc))
            self.assertEqual(self.ecs.update_service.call_count,2)
            self.ecs.update_service.reset_mock()
            run("nightly", self.ecs, datetime(2026,month,5,hour+1,0,tzinfo=timezone.utc))
            self.ecs.update_service.assert_not_called()

    def test_invalid_input_and_missing_service_fail_closed(self):
        with self.assertRaises(ValueError):
            run("delete", self.ecs)
        self.ecs.describe_services.return_value["services"].pop()
        with self.assertRaises(RuntimeError):
            run("stop", self.ecs)
        self.ecs.update_service.assert_not_called()

    def test_draining_is_not_stable(self):
        self.ecs.describe_services.return_value["services"][0]["desiredCount"]=0
        self.assertFalse(run("status",self.ecs)["stable"])

class TerraformOwnership(unittest.TestCase):
    def test_runtime_owns_counts(self):
        from pathlib import Path
        for filename in ("main.tf", "registry.tf"):
            source = (Path(__file__).resolve().parents[1] / "agentgateway" / "solo" / filename).read_text()
            service = source.split('resource "aws_ecs_service"', 1)[1].split("\n}", 1)[0]
            self.assertIn("ignore_changes = [desired_count]", service)


class TestProductionSchedule(unittest.TestCase):
    def test_nightly_shutdown_is_disabled(self):
        from pathlib import Path
        template = Path(__file__).with_name("stack.yaml").read_text()
        schedule = template.split("  Nightly:\n")[1].split("\n  GitHub:")[0]
        self.assertIn("      State: DISABLED\n", schedule)

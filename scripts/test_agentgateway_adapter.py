import unittest

from agentgateway_adapter import revision


class Scope(unittest.TestCase):
    def test_only_adapter_image_changes(self):
        image = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:"
        active = {"family": "agentgateway-mumbai", "taskDefinitionArn": "previous",
                  "revision": 15, "cpu": "512", "containerDefinitions": [
                      {"name": "solo", "image": "native"},
                      {"name": "adapter", "image": image + "a"*64, "environment": [{"name": "test"}]}]}
        after = revision(active, image + "a"*64, image + "b"*64)
        self.assertEqual(after["containerDefinitions"][1]["image"], image + "b"*64)
        self.assertEqual(after["containerDefinitions"][0], active["containerDefinitions"][0])
        self.assertEqual(after["containerDefinitions"][1]["environment"], [{"name": "test"}])
        self.assertNotIn("revision", after)
        for old, new in [(image+"c"*64, image+"b"*64), (image+"a"*64, "other:latest")]:
            with self.assertRaises(ValueError):
                revision(active, old, new)

class ImageGate(unittest.TestCase):
    def test_scan_registration_and_critical_findings(self):
        from agentgateway_scan import verify
        records = iter([None, {"imageScanStatus": {"status": "IN_PROGRESS"}},
                        {"imageScanStatus": {"status": "COMPLETE"}, "imageScanFindings": {}}])
        verify(lambda: next(records), lambda _: None)
        for item in [None, {"imageScanStatus": {"status": "FAILED"}},
                     {"imageScanStatus": {"status": "COMPLETE"},
                      "imageScanFindings": {"findingSeverityCounts": {"CRITICAL": 1}}}]:
            with self.assertRaises(SystemExit):
                verify(lambda: item, lambda _: None)

class Registration(unittest.TestCase):
    def test_registration_uses_writable_fields_only_and_preserves_settings(self):
        from agentgateway_adapter import writable
        template = {"networkMode": "", "containerDefinitions": [{"name": "", "essential": True, "portMappings": [{}], "command": [""]}]}
        task = {"networkMode":"awsvpc","newMetadata":"ignore","containerDefinitions":[
            {"name":"solo","essential":True,"portMappings":[],"command":["-c","private"],"runtimeId":"omit"}]}
        self.assertEqual(writable(task,template),{"networkMode":"awsvpc","containerDefinitions":[
            {"name":"solo","essential":True,"command":["-c","private"]}]})

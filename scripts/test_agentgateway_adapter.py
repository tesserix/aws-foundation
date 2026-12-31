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

class SdkValidation(unittest.TestCase):
    def test_validate_exact_request_without_generating_gpu_output(self):
        from agentgateway_adapter import validate_request
        from unittest.mock import Mock
        validator = Mock()
        client = Mock()
        payload = {"family": "agentgateway-mumbai", "containerDefinitions": [{"name":"adapter"}]}
        validate_request(client, payload, validator)
        validator.assert_called_once_with(payload, client.meta.service_model.operation_model.return_value.input_shape)
        client.register_task_definition.assert_not_called()

class PawSenseEnrollment(unittest.TestCase):
    def test_one_consistent_immutable_identity_only(self):
        import json
        from agentgateway_adapter import enroll_pawsense
        current, new = "a"*26, "b"*26
        env = {"name":"MACHINE_CLIENTS","value":json.dumps({"existing":current})}
        policy = {"rules":[{"allow":"jwt.client_id in ['"+current+"'] && request.method == 'POST'"}]}
        solo = {"name":"solo","command":["-c",json.dumps({"llm":{"policies":{"authorization":policy}}})]}
        containers = [solo,{"name":"adapter","environment":[env]}]
        for bad in ["", current, "x'*26"]:
            with self.assertRaises(ValueError):
                enroll_pawsense(containers,bad)
        enroll_pawsense(containers,new)
        self.assertEqual(json.loads(env["value"]),{"existing":current,"pawsense-api-production":new})
        self.assertIn("['"+current+"','"+new+"']",solo["command"][1])
        enroll_pawsense(containers,new)
        with self.assertRaises(ValueError):
            enroll_pawsense(containers,"c"*26)
        env["value"] = json.dumps({"existing":current})
        with self.assertRaises(ValueError):
            enroll_pawsense(containers,new)

class GeneralEnrollment(unittest.TestCase):
    def test_named_actor_added_beside_existing_clients(self):
        import json
        from agentgateway_adapter import enroll, ENROLLABLE
        self.assertEqual(sorted(ENROLLABLE), ["kora-api-development", "mark8ly-development", "mark8ly-production", "mothersden-marketing-production", "pawsense-api-production"])
        current, new = "a"*26, "b"*26
        env = {"name":"MACHINE_CLIENTS","value":json.dumps({"existing":current})}
        policy = {"rules":[{"allow":"jwt.client_id in ['"+current+"'] && request.method == 'POST'"}]}
        solo = {"name":"solo","command":["-c",json.dumps({"llm":{"policies":{"authorization":policy}}})]}
        containers = [solo,{"name":"adapter","environment":[env]}]
        enroll(containers,"mark8ly-development",new)
        self.assertEqual(json.loads(env["value"]),{"existing":current,"mark8ly-development":new})
        self.assertIn("['"+current+"','"+new+"']",solo["command"][1])
        with self.assertRaises(ValueError):
            enroll(containers,"unknown-actor","c"*26)
        with self.assertRaises(ValueError):
            enroll(containers,"pawsense-api-production",new)

    def test_pinned_ids_match_their_hashes(self):
        import hashlib
        from agentgateway_adapter import pinned
        self.assertEqual(pinned("mark8ly-development","5jtvvsjr0s2gdpjp96jbhshiqk"),"5jtvvsjr0s2gdpjp96jbhshiqk")
        self.assertEqual(pinned("kora-api-development","6ggm5p690eqv3tdhnnlk1d4g85"),"6ggm5p690eqv3tdhnnlk1d4g85")
        with self.assertRaises(SystemExit):
            pinned("mark8ly-development","b"*26)

    def test_mark8ly_production_pin(self):
        from agentgateway_adapter import pinned
        self.assertEqual(pinned("mark8ly-production","7ubssq8cbbdeg113jrotfvbv07"),"7ubssq8cbbdeg113jrotfvbv07")
        with self.assertRaises(SystemExit):
            pinned("mark8ly-production","5jtvvsjr0s2gdpjp96jbhshiqk")

"""Roll the Mumbai adapter image without exporting task configuration."""
import copy
import hashlib
import os
import json
import re
import subprocess
import sys

NAME = "agentgateway-mumbai"
PREFIX = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:"


# Actor -> (workflow switch, repository variable holding the client ID, SHA-256 of that ID).
# The hash pins the reviewed ID, so changing the variable alone cannot enroll another client.
ENROLLABLE = {
    "mothersden-marketing-production": ("ENROLL_MOTHERSDEN", "MOTHERSDEN_CLIENT",
                                      "4a6f7d91ba584d8d024b35a32aa96d06c66c4c8c421ce055a08265e54ed934ff"),
    "pawsense-api-production": ("ENROLL_PAWSENSE", "PAWSENSE_CLIENT",
                                "3ba8eb09dbd17033f6f18a164966bf4d66be7ae3493f94d1faca583e442cf802"),
    "mark8ly-development": ("ENROLL_MARK8LY_DEVELOPMENT", "MARK8LY_DEVELOPMENT_CLIENT",
                            "711236246b72d3d062c6c24d0ad1cfc0f3dd98a6bbdb1ead73891abc588db2bd"),
    "mark8ly-production": ("ENROLL_MARK8LY_PRODUCTION", "MARK8LY_PRODUCTION_CLIENT",
                           "cc379c3b07d12ed7bf50fccc53898e13c952560a88f3e5a89729738c8b024d52"),
    "kora-api-development": ("ENROLL_KORA_DEVELOPMENT", "KORA_DEVELOPMENT_CLIENT",
                             "ae0d2d616f5a334a32a7ad04329bba94050fff44762b2cccc2462ada67f2f890"),
}


def pinned(actor, client):
    if hashlib.sha256(client.encode()).hexdigest() != ENROLLABLE[actor][2]:
        raise SystemExit(actor + " registration mismatch")
    return client


def enroll_pawsense(containers, client):
    enroll(containers, "pawsense-api-production", client)


def enroll(containers, actor, client):
    """Extend both checks together. Never substitute or remove an existing client."""
    if actor not in ENROLLABLE:
        raise ValueError("Unknown actor")
    if not re.fullmatch("[a-z0-9]{25,26}", client):
        raise ValueError("Invalid client")
    items = {c["name"]: c for c in containers}
    entry, = [e for e in items["adapter"]["environment"] if e["name"] == "MACHINE_CLIENTS"]
    clients = json.loads(entry["value"])
    command = items["solo"]["command"]
    config = json.loads(command[1])
    rule, = config["llm"]["policies"]["authorization"]["rules"]
    match = re.findall(r"jwt\.client_id in \[('[a-z0-9]{25,26}'(?:,'[a-z0-9]{25,26}')*)\]", rule["allow"])
    if len(match) != 1 or sorted(match[0].replace("'", "").split(",")) != sorted(clients.values()):
        raise ValueError("Inconsistent gateway client bindings")
    if clients.get(actor) == client:
        return
    if actor in clients or client in clients.values():
        raise ValueError("Client binding conflict")
    clients[actor] = client
    rule["allow"] = rule["allow"].replace(match[0], match[0] + ",'" + client + "'", 1)
    entry["value"] = json.dumps(clients, separators=(",", ":"))
    command[1] = json.dumps(config, separators=(",", ":"))


def revision(task, old, new):
    output = copy.deepcopy(task)
    if task["family"] != NAME or not re.fullmatch(re.escape(PREFIX) + "[0-9a-f]{64}", new):
        raise ValueError("Unexpected target")
    containers = output["containerDefinitions"]
    if sorted(c["name"] for c in containers) != ["adapter", "solo"]:
        raise ValueError("Unexpected task")
    adapter = next(c for c in containers if c["name"] == "adapter")
    if adapter["image"] != old:
        raise ValueError("Live image changed, re-plan")
    adapter["image"] = new
    for key in ("taskDefinitionArn", "revision", "status", "requiresAttributes",
                "compatibilities", "registeredAt", "registeredBy", "deregisteredAt"):
        output.pop(key, None)
    return output


def writable(task, template):
    # The runner may expose newer describe-only metadata. Keep the registration
    # inputs, preserving maps such as logs, secret references and environment.
    result = {key: value for key, value in task.items() if key in template}
    fields = template["containerDefinitions"][0]
    result["containerDefinitions"] = [
        {key: value for key, value in container.items() if key in fields and value != []}
        for container in task["containerDefinitions"]
    ]
    return result


def validate_request(client, payload, validate):
    shape = client.meta.service_model.operation_model("RegisterTaskDefinition").input_shape
    try:
        validate(payload, shape)
    except Exception:
        raise SystemExit("Invalid task registration request") from None


def ecs(*args):
    result = subprocess.run(["aws", "ecs", *args, "--region", "ap-south-1", "--output", "json"],
                            capture_output=True)
    if result.returncode:
        raise SystemExit(args[0] + " failed")
    return json.loads(result.stdout or b"{}")


def current():
    service, = ecs("describe-services", "--cluster", NAME, "--services", NAME)["services"]
    if service["desiredCount"] < 1 or service["runningCount"] != service["desiredCount"] or len(service["deployments"]) != 1:
        raise SystemExit("Service not stable")
    if service["desiredCount"] == 1 and service["deploymentConfiguration"]["maximumPercent"] < 200:
        raise SystemExit("Insufficient capacity for rolling update")
    return service["taskDefinition"]


if __name__ == "__main__":
    action, expected, digest = sys.argv[1:]
    active = current()
    if not re.fullmatch("arn:aws:ecs:ap-south-1:916521377677:task-definition/" + NAME + ":[0-9]+", active):
        raise SystemExit("Unexpected service")
    task = ecs("describe-task-definition", "--task-definition", active)["taskDefinition"]
    proposal = revision(task, PREFIX + expected, PREFIX + digest)
    for actor, (switch, variable, _) in ENROLLABLE.items():
        if os.getenv(switch) == "true":
            enroll(proposal["containerDefinitions"], actor, pinned(actor, os.environ[variable]))
    template = ecs("register-task-definition", "--generate-cli-skeleton", "input")
    proposal = writable(proposal, template)
    import boto3
    from botocore.validate import validate_parameters
    from botocore.exceptions import ClientError
    client = boto3.client("ecs", region_name="ap-south-1")
    validate_request(client, proposal, validate_parameters)
    if action == "plan":
        print(active)
    elif action == active:
        try:
            new = client.register_task_definition(**proposal)["taskDefinition"]["taskDefinitionArn"]
        except ClientError as exc:
            raise SystemExit("Registration failed: " + exc.response["Error"]["Code"]) from None
        if current() != active:
            raise SystemExit("Concurrent change, re-plan")
        ecs("update-service", "--cluster", NAME, "--service", NAME, "--task-definition", new)
        ecs("wait", "services-stable", "--cluster", NAME, "--services", NAME)
        if current() != new:
            raise SystemExit("Revision did not stabilize")
        print("Stable", new)
    else:
        raise SystemExit("Unexpected task revision")

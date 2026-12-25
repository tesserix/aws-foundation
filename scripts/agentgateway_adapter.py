"""Roll the Mumbai adapter image without exporting task configuration."""
import copy
import json
import re
import subprocess
import sys

NAME = "agentgateway-mumbai"
PREFIX = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:"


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

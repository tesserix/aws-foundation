"""The only runtime controls are the two shared Mumbai services."""
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

CLUSTER = "agentgateway-mumbai"
SERVICES = [CLUSTER, "agentic-registry"]


def run(action, ecs, now=None):
    if action == "nightly":
        local = (now or datetime.now(timezone.utc)).astimezone(ZoneInfo("Australia/Melbourne"))
        if local.hour != 23:
            return {"skipped": True}
        action = "stop"
    if action not in ("start", "stop", "status"):
        raise ValueError("Unknown action")
    response = ecs.describe_services(cluster=CLUSTER, services=SERVICES)
    services = response["services"]
    if response.get("failures") or {s["serviceName"] for s in services if s["status"] == "ACTIVE"} != set(SERVICES):
        raise RuntimeError("Expected both Platform services")
    target = {"start": 2, "stop": 0}.get(action)
    result = {}
    stable = True
    for service in services:
        name = service["serviceName"]
        desired = service["desiredCount"]
        if target is not None and desired != target:
            ecs.update_service(cluster=CLUSTER, service=name, desiredCount=target)
            stable = False
        running = service["runningCount"]
        result[name] = {"desired": desired, "running": running, "pending": service["pendingCount"]}
        stable &= running == desired and not service["pendingCount"] and all(
            d.get("rolloutState") == "COMPLETED" for d in service["deployments"]
        )
    return {"services": result, "stable": stable}


def handler(event, context):
    import boto3
    if not context.invoked_function_arn.startswith("arn:aws:lambda:ap-south-1:916521377677:function:"):
        raise RuntimeError("Wrong account or region")
    return run(event["action"], boto3.client("ecs", region_name="ap-south-1"))

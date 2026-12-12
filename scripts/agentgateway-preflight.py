#!/usr/bin/env python3
"""Read-only readiness checks. Never print credential material or raw CLI errors."""
import argparse
import json
import subprocess
import sys


def query(command):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=25, check=False)
        if result.returncode:
            return None
        return json.loads(result.stdout)
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return None


def inspect(profile, run=query):
    aws = ["aws", "--profile", profile, "--region", "ap-southeast-2"]
    identity = run(aws + ["sts", "get-caller-identity"])
    checks = {"aws_production_identity": bool(identity and identity.get("Account") == "838547582458")}
    checks["dedicated_deployment_role"] = bool(checks["aws_production_identity"] and ":assumed-role/agentgateway-production-deploy/" in identity.get("Arn", ""))
    checks["sydney_gateway_read_access"] = checks["aws_production_identity"] and run(aws + ["bedrock-agentcore-control", "list-gateways", "--max-results", "1"]) is not None
    project = run(["gcloud", "projects", "describe", "tesseracthub-480811", "--format=json(projectId,projectNumber)"])
    checks["gcp_project_read_access"] = bool(project and project.get("projectId") == "tesseracthub-480811")
    checks["gcp_federation_read_access"] = checks["gcp_project_read_access"] and run(["gcloud", "iam", "workload-identity-pools", "list", "--location=global", "--project=tesseracthub-480811", "--format=json(name)"]) is not None
    return {"account": "838547582458", "aws_region": "ap-southeast-2", "gcp_project": "tesseracthub-480811", "vertex_location": "australia-southeast1", "checks": checks, "ready_for_authenticated_plan": all(checks.values()), "production_approval": "required separately for the reviewed plans"}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", required=True)
    args = parser.parse_args()
    report = inspect(args.profile)
    print(json.dumps(report, indent=2))
    sys.exit(0 if report["ready_for_authenticated_plan"] else 1)

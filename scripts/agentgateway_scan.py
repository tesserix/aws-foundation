"""Allow ECR to register the scan after an immutable image push."""
import json
import re
import subprocess
import sys
import time


def verify(fetch, sleep):
    for _ in range(60):
        row = fetch()
        status = row.get("imageScanStatus", {}).get("status") if row else None
        if status == "COMPLETE" and isinstance(row.get("imageScanFindings"), dict):
            counts = row["imageScanFindings"].get("findingSeverityCounts", {})
            if counts.get("CRITICAL", 0):
                raise SystemExit("Critical ECR findings")
            print("Image scan complete, no critical findings")
            return
        if status not in (None, "PENDING", "IN_PROGRESS"):
            raise SystemExit("Image scan failed")
        sleep(5)
    raise SystemExit("Timed out waiting for ECR scan")


def scan():
    digest = sys.argv[1]
    if not re.fullmatch(r"sha256:[a-f0-9]{64}", digest):
        raise SystemExit("Invalid adapter digest")
    result = subprocess.run(["aws", "ecr", "describe-image-scan-findings",
        "--repository-name", "agentgateway-adapter", "--image-id", "imageDigest=" + digest,
        "--region", "ap-south-1", "--output", "json"], capture_output=True)
    if result.returncode:
        if b"ScanNotFoundException" in result.stderr:
            return None
        raise SystemExit("Could not read scan status")
    return json.loads(result.stdout)


if __name__ == "__main__":
    verify(scan, time.sleep)

#!/usr/bin/env python3
"""Initialize the development Resend secret once, without exposing its value."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


def aws(*args):
    result = subprocess.run(["aws", *args, "--profile", "tesserix-development", "--region", "ap-south-1", "--output", "json"], capture_output=True)
    if result.returncode:
        raise SystemExit("AWS email secret operation failed")
    return json.loads(result.stdout or "{}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    args = parser.parse_args()
    if aws("sts", "get-caller-identity")["Account"] != "737498657979":
        raise SystemExit("Unexpected AWS account")
    name = "co-parenting/development/email-resend"
    if aws("secretsmanager", "list-secret-version-ids", "--secret-id", name).get("Versions"):
        raise SystemExit("Email secret already initialized; no rotation performed")
    raw = args.source.read_text().strip()
    try:
        value = json.loads(raw)
    except ValueError:
        value = None
    if isinstance(value, dict):
        raw = next((value[k] for k in ("RESEND_API_KEY", "resend_api_key", "api_key") if isinstance(value.get(k), str)), "")
    elif not raw.startswith("re_"):
        matches = re.findall(r"(?m)^\s*(?:RESEND_API_KEY|resend_api_key)\s*=\s*['\"]?(re_[A-Za-z0-9_-]+)['\"]?\s*$", raw)
        raw = matches[0] if len(matches) == 1 else ""
    if not re.fullmatch(r"re_[A-Za-z0-9_-]{10,256}", raw):
        raise SystemExit("Source does not contain a recognized Resend key")
    path = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", prefix="cg-email-", delete=False) as f:
            path = f.name
            os.chmod(path, 0o600)
            f.write(raw)
        aws("secretsmanager", "put-secret-value", "--secret-id", name, "--secret-string", "file://" + path)
    finally:
        if path:
            os.unlink(path)
    print("Development email secret initialized; credential value withheld")


if __name__ == "__main__":
    main()

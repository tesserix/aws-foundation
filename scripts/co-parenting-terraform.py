#!/usr/bin/env python3
"""Run the dev stack using the existing operator-only DNS credential source."""
import json
import os
from pathlib import Path
import subprocess
import sys

identity = subprocess.run(['aws', 'sts', 'get-caller-identity', '--profile', 'tesserix-development', '--output', 'json'], capture_output=True)
if identity.returncode or json.loads(identity.stdout).get('Account') != '737498657979':
    raise SystemExit('Verified AWS development identity is required')
credential = subprocess.run(['gcloud', 'secrets', 'versions', 'access', 'latest', '--secret=prod-cloudflare-api-token', '--project=tesseracthub-480811', '--account=unidevidp@gmail.com'], capture_output=True)
if credential.returncode:
    raise SystemExit('Authorized DNS credential source could not be read')
environment = dict(os.environ, AWS_PROFILE='tesserix-development', CLOUDFLARE_API_TOKEN=credential.stdout.decode().strip())
stack = Path(__file__).resolve().parent.parent / 'products/co-parenting/development'
result = subprocess.run(['terraform', '-chdir=' + str(stack), *sys.argv[1:]], env=environment)
raise SystemExit(result.returncode)

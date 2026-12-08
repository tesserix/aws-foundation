#!/usr/bin/env bash
set -euo pipefail
umask 077
fail() { printf '%s\n' 'Cannot verify immutable development snapshot provenance.' >&2; exit 1; }
snapshot=$(jq -er '.snapshot_id | strings | select(test("^development-shared-seed-[a-z0-9-]{1,128}$"))' 2>/dev/null) || fail
account=$(aws sts get-caller-identity --region ap-south-1 --query Account --output text --cli-connect-timeout 10 --cli-read-timeout 30 2>/dev/null) || fail
[[ "$account" == 737498657979 ]] || fail
capture=$(mktemp "${TMPDIR:-/tmp}/parallel-snapshot.XXXXXX")
trap 'rm -f "$capture"' EXIT
aws rds describe-db-snapshots --region ap-south-1 --db-snapshot-identifier "$snapshot" --snapshot-type manual \
  --query 'DBSnapshots[].{id:DbiResourceId,arn:DBSnapshotArn,source:DBInstanceIdentifier,status:Status,encrypted:Encrypted,engine:Engine,port:Port,vpc:VpcId}' \
  --output json --cli-connect-timeout 10 --cli-read-timeout 30 > "$capture" 2>/dev/null || fail
jq -e --arg snapshot "$snapshot" '
  type=="array" and length==1 and
  .[0].id=="db-INTIDZYQMZQ65HSYHGPVRMOYII" and
  .[0].arn==("arn:aws:rds:ap-south-1:737498657979:snapshot:"+$snapshot) and
  .[0].source=="development-dbinstance" and .[0].status=="available" and
  .[0].encrypted==true and .[0].engine=="postgres" and .[0].port==5432 and
  .[0].vpc=="vpc-00fc458c02b82ce74"
' "$capture" >/dev/null 2>/dev/null || fail
printf '%s\n' '{"verified":"true"}'

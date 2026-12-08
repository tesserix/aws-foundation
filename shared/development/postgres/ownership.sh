#!/usr/bin/env bash
set -euo pipefail
umask 077

fail() { printf '%s\n' 'Cannot verify release of the existing shared RDS from SST ownership.' >&2; exit 1; }

capture=$(mktemp "${TMPDIR:-/tmp}/shared-rds-ownership.XXXXXX")
trap 'rm -f "$capture"' EXIT
head_json=$(aws s3api head-object --bucket sst-state-nxctbernenoa \
  --key app/mark8ly/development.json --expected-bucket-owner 737498657979 \
  --region ap-south-1 --cli-connect-timeout 10 --cli-read-timeout 30 \
  --query '{size:ContentLength,etag:ETag}' 2>/dev/null) || fail
printf '%s' "$head_json" | jq -e '(.size|type)=="number" and .size>0 and .size<=16777216 and (.etag|type)=="string" and (.etag|length)>0 and (.etag|length)<128' >/dev/null || fail
etag=$(printf '%s' "$head_json" | jq -r '.etag')
aws s3api get-object --bucket sst-state-nxctbernenoa \
  --key app/mark8ly/development.json --expected-bucket-owner 737498657979 \
  --if-match "$etag" --region ap-south-1 --cli-connect-timeout 10 --cli-read-timeout 30 \
  "$capture" >/dev/null 2>/dev/null || fail

jq -se '
  if length!=1 or .[0].version!=3 or (.[0].checkpoint.latest.resources|type)!="array" then error("unsupported state") else .[0].checkpoint.latest.resources end
  | . as $resources
  | "urn:pulumi:development::mark8ly::sst:aws:Postgres::Db" as $parent
  | "urn:pulumi:development::mark8ly::aws:ec2/securityGroup:SecurityGroup::Db" as $group
  | any($resources[];
      .external!=true and (
        .type=="sst:sst:Version" and
        .urn=="urn:pulumi:development::mark8ly::sst:aws:Postgres$sst:sst:Version::DbVersion" and
        .parent==$parent and .custom!=true and ((.id // "")=="") and
        .outputs.target=="Db" and .outputs.version==2
      | not) and (
        .parent==$parent or
        ((.urn // "") | startswith("urn:pulumi:development::mark8ly::sst:aws:Postgres$")) or
        .urn==$group or
        .id=="sg-03269522663f1e0c4" or
        (.type=="aws:rds/instance:Instance" and (.id=="db-INTIDZYQMZQ65HSYHGPVRMOYII" or .id=="mark8ly-development-dbinstance-ddaaokfm" or .id=="development-dbinstance"))
      )
    ) as $owned
  | any($resources[]; .external==true and .type=="aws:rds/instance:Instance" and (.id=="db-INTIDZYQMZQ65HSYHGPVRMOYII" or .id=="mark8ly-development-dbinstance-ddaaokfm" or .id=="development-dbinstance")) as $referenced
  | any($resources[]; .external==true and .type=="aws:ec2/securityGroup:SecurityGroup" and .id=="sg-063735a2a54bb3fa3" and .urn=="urn:pulumi:development::mark8ly::aws:ec2/securityGroup:SecurityGroup::SharedApp") as $sharedClient
  | all(["MarketplaceAdminFunction","MarketplaceStorefrontFunction"][]; . as $name |
      any($resources[]; .type=="aws:lambda/function:Function" and
        .urn==("urn:pulumi:development::mark8ly::sst:aws:Function$aws:lambda/function:Function::"+$name) and
        .outputs.vpcConfig.vpcId=="vpc-0bdd0f13b1cb22fdd" and
        (.outputs.vpcConfig.securityGroupIds | index("sg-063735a2a54bb3fa3")!=null))) as $moved
  | {released: (if ($owned|not) and ($referenced or ($sharedClient and $moved)) then "true" else "false" end)}
' "$capture" 2>/dev/null || fail

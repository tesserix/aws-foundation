# Shared platform-account resources

Postgres and edge WAF for the tesserix platform stack (console, platform-api from tesserix-home)
in the platform account (`916521377677`), replacing GKE's CNPG `tesserix-postgres`. Same pattern
and SSM contract as `../prod`; runs from the management profile.

| What | Where | SSM (ap-south-1) |
|---|---|---|
| VPC, fck-nat | `accounts` `module.network_platform` (`10.30.0.0/16`) | `/platform/network/*` |
| Postgres 17, `db.t4g.micro`, single-AZ, private, TLS forced | `platform-postgres` | `/platform/postgres/*` |
| Client security group for the stack | platform VPC | `/platform/postgres/clients/tesserix/security-group-id` |
| Edge WAF for CloudFront (count mode) | us-east-1 | `/platform/waf/cloudfront-web-acl-arn` |

## Apply

Network first (it publishes the SSM parameters this stack reads):

```sh
aws login --profile tesserix-mgmt
(cd ../../accounts && terraform plan -target=module.network_platform -out platform-net.plan && terraform apply platform-net.plan)
terraform init -backend-config="bucket=<state_bucket from bootstrap>"
terraform test
terraform plan -out platform.plan      # expect only creates
terraform apply platform.plan
```

WAF: same count-then-block flow as `../prod` (`-var waf_block=true` after reading samples).

# Shared production resources

Owned by foundation from day one. Products only reference these through SSM; product teardown
can never remove them. Runs into the prod account (`838547582458`) from the management profile,
like `../../accounts`.

| What | Where | SSM (ap-south-1) |
|---|---|---|
| Postgres 17, `db.t4g.small`, single-AZ, private, TLS forced | `prod-postgres` in the prod VPC (`accounts` `network_prod`) | `/platform/postgres/*` (same fields as development) |
| One client security group per product; DB accepts only these and the NAT (SSM port-forward) | prod VPC | `/platform/postgres/clients/<product>/security-group-id` |
| Edge WAF for CloudFront | us-east-1 (AWS only allows CloudFront ACLs there); no logging | `/platform/waf/cloudfront-web-acl-arn` |
| WAF for Cognito user pools | ap-south-1 | `/platform/waf/cognito-web-acl-arn` |

Today only mark8ly uses the instance. Kora and roamie get a second instance with its own prefix
when they reach prod (decided 2026-12-08).

## Apply

```sh
aws login --profile tesserix-mgmt
terraform init -backend-config="bucket=<state_bucket from bootstrap>"
terraform test
terraform plan -out prod.plan      # expect only creates on first apply
terraform apply prod.plan
```

## WAF: count first, then block

Both ACLs start with every rule counting (`waf_block = false`). After cutover, read the sampled
requests in the WAF console (us-east-1 for the edge ACL) for false positives, then apply with
`-var waf_block=true`. The Common rule set's 8 KB body-size rule always counts only.

## What a product does

- Attach `aws_security_group` from `/platform/postgres/clients/<product>/security-group-id` to
  its Lambdas and Fargate tasks.
- Create its own database and login roles with a one-off bootstrap task that reads
  `admin-secret-arn`; apps never read the master secret. Revoke `CONNECT` from `PUBLIC`.
- Set `webAclId` on every CloudFront distribution and create one `aws.wafv2.WebAclAssociation`
  per Cognito user pool, from the SSM ARNs above.

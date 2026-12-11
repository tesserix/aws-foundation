# Co-parenting AWS development

This stack owns the co-parenting AWS resources in account `737498657979`, Mumbai
(`ap-south-1`). The application and SQL migrations remain in
`kushwaha-samyak/co-parenting`. This stack never manages or replaces shared RDS,
its master credential, the shared VPC, NAT, or another product's database.

The shared VPC is `vpc-0bdd0f13b1cb22fdd`; the verified RDS resource is
`db-3JVMXNZ43HN2PRVLUOVJWQSAQU` (`development-shared-postgres`). Two dedicated
private subnets, `10.40.20.0/24` and `10.40.21.0/24`, have no public addresses.
Their own route table uses the existing shared NAT's retained private ENI.
The product security group has no ingress; egress permits HTTPS and PostgreSQL
only to the shared RDS security group. This is workload isolation inside the
shared VPC, not a separate VPC or a no-egress subnet.

The API Lambda has concurrency 2 and at most two DB connections per instance;
the migration Lambda has concurrency 1 and at most two connections. The six
connection budget is published under
`/platform/postgres/clients/co-parenting/connection-budget`. There is no new NAT
or RDS instance. New spend includes the hosted zone, two stored credentials,
Lambda/API usage, Cognito active users, logs and shared data transfer. All
supported resources receive product, environment, owner, managed-by and cost-center
tags. Shared RDS/NAT costs remain shared rather than being retagged to this app.

Cognito disables self-registration. Only `samyak.rout@gmail.com` (synthetic Alex)
and `ranjeetSinghKushwaha07@gmail.com` (synthetic Jordan) are created. Runtime
access binds their immutable Cognito subjects; adding another pool user does not
grant API access. Invitations are suppressed. New accounts must complete their
own password recovery after initial account provisioning; no password is checked
into source or sent by deployment. Access and ID tokens expire after five
minutes; refresh tokens expire after one day and can be revoked. JWT revocation
is bounded by that five-minute access-token lifetime.

`co-parenting-dev.tesserix.app` has a dedicated Route53 zone and four DNS-only
NS records in the existing Cloudflare `tesserix.app` zone. Existing parent/apex
and wildcard records are preserved. The API execute-api hostname is disabled.
The desired `enable_api` setting is true after database/migration/delegation
acceptance. A first installation can explicitly set it false while provisioning;
this is an installation gate, not auth.

Run `python3 scripts/co-parenting-terraform.py init` from the foundation repo.
The operator wrapper verifies the dev identity and reads the **existing** DNS
operator token from its existing GCP secret store into the provider environment.
This is deployment access only: no GCP integration or new GCP runtime secret is
created, and no token appears in source, arguments, logs or Terraform inputs.
For CI validation, both providers are mocked; no cloud credential is needed.

Build the application ZIPs with its `scripts/build-lambda.sh`, then plan with
`-var artifact_directory=/absolute/path/to/co-parenting/.local/lambda`. Store
saved plans/logs privately. Review a creation-only plan; apply the exact saved
plan with the operator wrapper. The initial install creates the logical database
and role credentials using the application's documented `cmd/provision`, then
invokes its migration Lambda. Enable the API only after those steps succeed.
The schema job is forward-only, checksummed, locked and transactional.

Terraform owns function configuration. After creation, code hashes and local
filenames are explicitly ignored because the application's tested deployment
workflow owns code releases, checks deployed hashes and runs migrations before
updating API code. Its OIDC role can update only the two product functions and
invoke only the migration function; it cannot read credentials or mutate IAM.
Restrict the application's `development` GitHub environment to `main`.

Checks: `terraform fmt -check -recursive`, `terraform validate`, and
`terraform test` (mocked account, RDS, private-subnet, identity and delegation
controls). Local/live acceptance is recorded in the application repository.
No production, destructive operation, credential rotation or automatic rollback
is part of this stack.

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

The API Lambda has concurrency 4 so parallel Swagger assets do not exhaust its
execution slots. Each instance permits at most two DB connections; the database
app role additionally caps the aggregate at four connections. The migration
Lambda has concurrency 1 and its role permits two connections. The six-connection
database budget is published under
`/platform/postgres/clients/co-parenting/connection-budget`. There is no new NAT
or RDS instance. New spend includes the hosted zone, three stored credentials and private S3 storage,
Lambda/API usage, Cognito active users, logs and shared data transfer. All
supported resources receive product, environment, owner, managed-by and cost-center
tags. Shared RDS/NAT costs remain shared rather than being retagged to this app.

Cognito clients permit Google sign-in only. Any verified Google user can use the
native app; application authorization creates a separate user/private workspace
and checks active group membership. The pre-sign-up Lambda rejects native and
unverified registration and links only the two pre-created developer accounts to
their Google identities. Terraform preserves Cognito’s runtime-managed `identities`
attribute so configuration updates cannot remove an established Google link.
Documentation is separately restricted to
`samyak.rout@gmail.com` and `ranjeetSinghKushwaha07@gmail.com` by immutable subject
and verified email. Documentation and mobile have distinct public PKCE clients.
Access/ID tokens expire after five minutes; refresh tokens after one day.

Google's dedicated project is `co-parenting-517401`. The downloaded OAuth web
credential is ingested directly into `co-parenting/development/google-oauth` in
AWS Secrets Manager, without displaying it. The pinned secret version is consumed
by `scripts/configure-co-parenting-google.py` through a Terraform installation
bridge. The native AWS provider lacks a write-only provider-details field; this
bridge avoids putting Google's client secret in Terraform state, logs or inputs.
The bridge is idempotent, validates the dev account/project/callback and never
resets an initialized user. New destination stubs are confirmed with discarded
random credentials; both clients disable native password authentication.

The private, versioned S3 bucket is `co-parenting-development-files-737498657979`.
It blocks public access, enforces TLS/AES256 and permits the API role only Get/Put
under `groups/*/files/*`. The app checks membership and metadata, issues short
write/read leases, and verifies the real object before publishing its ready state.
Migration/signup roles do not have file or Google-secret read access. The product
route table uses the existing S3 gateway endpoint. Signup Lambda uses the same
dedicated private subnets; it has no database credentials.

`co-parenting-dev.tesserix.app` has a dedicated Route53 zone and four DNS-only
NS records in the existing Cloudflare `tesserix.app` zone. Existing parent/apex
and wildcard records are preserved. The API execute-api hostname is disabled.
The desired `enable_api` setting is true after database/migration/delegation
acceptance. A first installation can explicitly set it false while provisioning;
this is an installation gate, not auth.

Run `python3 scripts/co-parenting-terraform.py init` from the foundation repo.
The operator wrapper verifies the dev identity and reads the **existing** DNS
operator token from its existing administrative DNS secret store (the retained `prod-cloudflare-api-token` name in GCP; usage here is limited to the dev delegation) into the provider environment.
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
updating API code. Its OIDC role can update only the API, migration and signup functions and
invoke only the migration function; it cannot read credentials or mutate IAM.
Restrict the application's `development` GitHub environment to `main`.

Checks: `terraform fmt -check -recursive`, `terraform validate`, and
`terraform test` (mocked account, RDS, private-subnet, identity and delegation
controls). Local/live acceptance is recorded in the application repository.
No AWS production, destructive operation, existing credential rotation or automatic rollback
is part of this stack.

For first installation, explicitly use `-var google_enabled=false`, ingest the
Google JSON into the managed secret, pin its version in source, then apply the
normal enabled configuration. Google OAuth brand/client/audience creation was
approved and performed through the Google Console because no general Google
OAuth-client creation API is available through this stack. The public `/about`
and `/privacy` pages are the Google consent references; docs and API data remain
protected. Removing an app group member revokes new API/file-ticket access;
already issued reads expire within one minute and writes within five minutes.

GitHub deployment trust uses the verified immutable owner/repository IDs
`367607038` / `1491954692` and the exact `development` environment. Mutable-name
subjects are not accepted. No static AWS access keys are used.

## Calendar activation

`enable_calendar` is enabled for development after the owner approved migration
0014 and deployment on 14 December 2026. An explicit false value disables the
runtime wiring. Migration 0014 is applied, Calendar API is enabled, and the
owner-approved owned-event scope and callback were saved/read back in project
`co-parenting-517401`, with the exact existing-client callback
`https://co-parenting-dev.tesserix.app/calendar/callback`, and configured scope `https://www.googleapis.com/auth/calendar.events.owned`.
Use the existing Google secret: preserve its downloaded `web` object and add an
immutable root `vaultKey` (base64 32 random bytes); never rotate an initialized
vault key or store its value in Terraform. The application accepts that nested
Google format. No new paid secret, scheduler or service is provisioned.

With `enable_calendar=true`, API/delivery receive only GetSecretValue on that
exact secret; delivery also receives BASE_URL. Existing email, CDN and database
configuration remains in place, and migrator/signup gain no Google-secret read.
Review a fresh saved plan against the latest owning source/state; do not apply
an older checkout that removes email/CDN settings. Tests use mocked providers
and prove configuration only, not live provider or device delivery. The existing
one-minute dispatch target processes calendar jobs without the app being open.

Public sensitive-scope verification and individual-parent consent remain separate
from runtime activation. No Google credential was rotated. The live saved plan
applied 2 IAM additions and 2 Lambda configuration updates with no deletions;
a subsequent plan matched configuration with no changes.

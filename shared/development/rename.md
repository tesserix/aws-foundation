# Shared development database rename and consumer cutover

The owner subsequently requested a **parallel new VPC and new shared RDS** for
Roamie, Mark8ly and Helivanta, keeping the existing Mark8ly stack running until
the replacement is verified. Follow [the parallel migration](parallel/README.md)
for the current target. The in-place adoption/rename below describes the retained
source and its recovery history; do not use it to redirect new products to the
old environment or retire the source during the parallel build.

Requested target: `development-dbinstance` in AWS account `737498657979`, region
`ap-south-1`, for Mark8ly, Roamie, fe3dr, Helivanta and future dev products. Keep
the existing physical instance, resource ID `db-INTIDZYQMZQ65HSYHGPVRMOYII`, KMS
key, logical databases, role passwords and SST password-lookup secret. This is
not an RDS replacement or production/data-copy migration. Product databases,
roles, credentials and migrations remain separately owned.

An RDS rename changes the DNS endpoint and can interrupt connections. Follow
[AWS's rename procedure](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_RenameInstance.html),
including DNS propagation. Read the new endpoint from AWS after readiness;
never substitute a CNAME for `verify-full` database TLS. Historic subnet,
parameter-group, secret and state-bucket names remain unchanged to avoid
unnecessary replacement. The neutral RDS identifier and shared ownership tags
make their purpose explicit without rotating credentials.

## Preparation and stop conditions

1. Verify dev SSO account/region; wait for Mark8ly's already-running main deploy
   to finish successfully. Do not cancel it during a migration or overwrite its
   application revision. Freeze the exact dev auto-deploy workflow and capture
   its prior state; no production workflow changes.
2. Capture the latest SST object/version/ETag, source SHAs, RDS configuration,
   parameters, groups and metadata-contract state under an owner-only directory.
   Create and wait for an encrypted manual RDS snapshot, recording its ARN and
   the immutable source resource ID. Never log state/secret payloads.
3. Require hosted validation of the foundation owner/metadata configurations,
   Mark8ly's guarded reference-only deployment and Roamie's renamed dev
   configuration. Persist the reference source before restoring auto-deploys.
   Main-source integration must follow the user's repository authorization.
4. Stop for an unexpected instance/resource ID, another writer/deploy, stale
   capture, unready snapshot, physical DB replacement/deletion, password change,
   unapproved schema action or an unsuccessful safe preview. No guard bypass,
   forced Terraform ownership, database recreation or automatic rollback.

## Cutover order

1. Follow the supported SST state-only release sequence in [the handoff](README.md).
   `DbPassword` is included. Verify only the named managed database records were
   removed and that AWS instance/groups/secrets remain unchanged.
2. Run a hosted safe SST preview, then deploy the reference-only Mark8ly source
   against the existing instance. Its deploy workflow uses `mode=reference-only`
   to skip schema migrations. The foundation ownership verifier must now return
   `released=true` and show the same immutable physical resource ID.
3. Create a fresh saved Terraform owner plan. Expected: five imports of existing
   resources; in-place RDS identifier/protection/backup/tag updates; TLS and
   ingress changes; local gate plus one retained Roamie client group and its
   non-secret SSM parameter. No RDS/secret create/delete/replacement, no secret
   version/password write. Inspect every action before applying. The rename is
   explicitly `apply_immediately=true`; check pending changes before applying.
4. Wait boundedly for the same resource ID to be `available` under
   `development-dbinstance`. Resolve its new endpoint and verify private,
   encrypted status, groups, backups, TLS parameter and snapshot provenance.
   Reconcile the metadata contract using its resource-ID lookup. Both source
   stacks discover by immutable resource ID and work before and after rename.
5. Run `node postgres/rename-connection.mjs --check`, then `--apply`. It updates
   only the three named Mark8ly SecureString DSNs, changing only the hostname.
   It validates all before any write and preserves credentials, database/port,
   TLS options, KMS key and parameter metadata. Existing versions provide
   recovery references; output contains only names/version numbers/status. A
   partial write stops with a generic error; recheck before continuing.
6. Run the guarded hosted Mark8ly reference-only deployment again. The endpoint
   revision in runtime configuration refreshes Lambda processes and ECS tasks
   so cached DSNs and existing connections reload. Verify API/DB readiness,
   workers, unchanged credentials and expected running revision. No unrelated
   schema migration is part of this run. Verify both Terraform plans converge
   and only restore the captured deploy setting once authoritative source is
   safe. If cutover fails, preserve evidence and request the named recovery
   action required by the working agreements.

## Roamie after Mark8ly acceptance

Roamie requires the renamed instance and its exact resource ID, private/encrypted
Postgres, the existing foundation VPC and foundation-approved runtime group from
`/platform/postgres/clients/roamie/security-group-id`. It references that group;
it never creates a physical RDS or modifies shared DB ingress. Foundation keeps
the client group and access outside product teardown.

Run Roamie's existing foundation, database, then application deployment phases.
Keep database initialization and schema migration explicitly selected against
`roamie_development`, with its own `roamie_migration` and `roamie_app` roles and
SSM credentials. Preserve existing passwords on retries. No production data
copy, role reuse or credential rotation. Runtime pools are capped at two
connections; two concurrent Lambdas plus one media task and one reminder task
need up to eight steady runtime connections. Measure the shared server's total
connection budget before allowing other products or increasing concurrency.

Verify real cross-product CONNECT/table/role denials, including legacy PUBLIC
grants with legitimate explicit grants preserved. Separate database names alone
are insufficient evidence. Verify TLS, idempotent bootstrap/schema replay,
unauthenticated denial, non-AI routes and the dev API hostname. AI remains
deferred on Roamie's existing GCP/Vertex boundary; no GKE deletion or production
cutover is included. Fe3dr and Helivanta follow the same separate-database/role
policy when their own migrations are implemented and verified.

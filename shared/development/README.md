# Shared development Postgres adoption

The owner subsequently requested a **parallel new VPC and new shared RDS** for
Roamie, Mark8ly and Helivanta, keeping the existing Mark8ly stack running until
the replacement is verified. Follow [the parallel migration](parallel/README.md)
for the current target. The in-place adoption/rename below describes the retained
source and its recovery history; do not use it to redirect new products to the
old environment or retire the source during the parallel build.

All development products use one physical RDS in account `737498657979`, Mumbai,
with independent logical databases, roles, migrations and scoped credentials.
The existing survivor is `mark8ly-development-dbinstance-ddaaokfm`, resource ID
`db-INTIDZYQMZQ65HSYHGPVRMOYII`. The user subsequently requested the shared name
`development-dbinstance`. The [rename and consumer cutover plan](rename.md)
supersedes the earlier preserve-identifier decision; credentials, physical
resource identity and supporting resource names remain unchanged.

| Stack                     | Purpose                                                                                   | Backend key                                      |
| ------------------------- | ----------------------------------------------------------------------------------------- | ------------------------------------------------ |
| `../../state/development` | Existing versioned encrypted dev Terraform backend, moved from Helivanta source ownership | `helivanta/development/bootstrap.tfstate`        |
| `postgres-contract`       | Five non-secret `/platform/postgres/*` SSM fields, referencing the existing instance      | `platform/development/postgres-contract.tfstate` |
| `postgres`                | Import/adopt instance, DB group, subnet/parameter groups and master-secret metadata       | `platform/development/postgres.tfstate`          |

The retained bucket/KMS/key names include `helivanta` for historical reasons;
renaming would replace state infrastructure and is deliberately avoided. State
bootstrap is a shared foundation dependency, never part of product teardown.
Do not leave two independently deployable source copies of bootstrap after the
handoff. Existing tags on the bucket/key remain until an approved relabeling.

## Verified baseline and captures

Protected before-adoption state and catalog proof are at
`~/.local/state/tesserix-shared-dev-rds/2026-12-08/` on the operator workstation.
This location contains confidential state and is never committed or uploaded as
a CI artifact. It includes the encrypted SST state, limited DB catalog metadata
and the rolled-back RDS role-capability result. No application row was read.
The role probe created only a non-login, ungranted role inside a rolled-back
transaction; zero probe roles remained. RDS accepts the required BYPASSRLS role
without granting it to application users.

Actual server `max_connections` is 79, with three superuser-reserved slots. The
only observed application login was `marketplace_app`, with five TLS connections;
no other unexpected login roles or user databases were found. Current client
source group is `sg-091cd627885432c8f`; administration uses the foundation NAT's
`sg-0b901852f095d6eda`. Helivanta's existing runtime group is
`sg-053106545d40da509`. The adoption configuration adds a retained Roamie client
group and replaces legacy VPC-wide port-5432 ingress with these four groups. It
requires TLS, preserving logical
replication. Connections/pools need bounded per-product budgets before serving
new traffic. A small existing instance is not evidence of shared load acceptance.

The existing OpenFGA role can currently connect to the marketplace database via
legacy grants. No role was changed by discovery. Database setup must first
preserve legitimate explicit grants, revoke PUBLIC access as reviewed and then
verify cross-product connection and table/role denials. Do not reuse the master
secret for product app connections or claim isolation from separate URI strings.

## Reviewed handoff order

1. Commit/push source and inspect the focused hosted checks. Initialize the state
   stack against the existing backend and confirm no resource changes; this is
   source ownership movement of the same state key, not a second bucket/key.
2. Apply a reviewed `postgres-contract` plan: exactly five SSM String parameters,
   no RDS changes or credential values. Metadata is independently useful before
   physical ownership is transferred; publishing it does not claim takeover.
3. Prepare Mark8ly's development-only `Postgres.get`/security-group references on
   a reviewed branch. The existing secret lookup tag is retained; app credential
   paths and the production branch's current ownership remain unchanged. Run its
   hosted `Shared Postgres reference preview`. Raw JSON and recipient inputs stay
   private; output contains only fixed database resource names and operations.
4. With the named ownership action approved, freeze Mark8ly's automatic dev deploy
   for the short handoff, capture the current SST object/version and verify no
   update is active. Use supported `sst state remove` operations for the exact
   database children (`DbInstance`, `DbSubnetGroup`, `DbParameterGroup`,
   `DbProxySecretVersion`, `DbProxySecret`, `DbPassword`) before removing `Db`.
   `DbPassword` is the existing random-password generator's state, not a request
   to change the password. In SST 4.17.2, removal matches every
   logical resource with that name: `Db` matches both the component and the DB
   group. The supported command repairs dependency references and does not
   delete physical AWS objects. Inspect each proposed removal; do not remove
   any unrelated record or perform an unvalidated raw JSON state edit.
5. Deploy the reviewed Mark8ly read-only reference from hosted CI. Its preview
   must show no physical DB dependency deletion/replacement/creation after the
   state-only release. Persist the reference in the authoritative source before
   reenabling automatic dev deploys; an old create-own-DB source is unsafe after
   state release. No data schema migration belongs in this infrastructure step.
6. Run `AWS_PROFILE=tesserix-development bash postgres/ownership.sh` from this
   directory. It must return `{"released":"true"}`. The verifier checks the
   bounded, ETag-pinned, expected-account SST snapshot without exposing secret
   fields, rejects every managed DB child/group and requires the exact external
   existing-instance reference. Unknown/unreadable state fails closed.
7. Create a fresh saved `postgres` plan with the direct dev SSO profile. Expect
   imports of the five existing resources, in-place protection/backup/TLS/ingress
   changes, the explicitly requested in-place rename, the Roamie client group
   and its metadata, a Terraform-local ownership gate and no physical RDS create/delete/
   replacement or password rotation. Recheck release proof immediately before
   applying; never apply a stale handoff plan after another deploy. The Terraform
   gate blocks every physical resource while SST ownership remains.
8. Verify Mark8ly health and permitted flows, instance identity/endpoint/key,
   enforced TLS, security-group sources and both owners' convergence; restore the
   captured automatic-deploy setting only once the authoritative reference is
   installed. Failure stops new work; do not rotate secrets or recreate RDS as a
   recovery shortcut. Restore the captured state/source only when consistent
   with which owner is active and obtain required rollback approval.
9. Submit and run the separately reviewed Helivanta database/role/schema task.
   RDS role capability is proven; full Helivanta schema/grants and foreign-role
   denials still need actual acceptance. New data is synthetic until an exact
   source/dataset is approved. Existing secret values are never printed.
10. After the named retirement is approved, capture encrypted manual/final
    snapshots of `helivanta-development`, state and restore references, verify
    no remaining client/work, and apply only the reviewed retirement plan.
    Retain Helivanta's storage key: S3/ECR use it. Keep shared RDS, shared state,
    backup material and the shared lookup secret outside product teardown.

Owner transfer, database migrations, deletion and rollback remain approval-gated
under the applicable working agreements. Prepared sources and passing mock tests
are not approval or a completed live handoff. No production reads, data copy,
secret rotation or application role broadening are part of this procedure.

## Live metadata and pre-handoff preview — 2026-12-08

Foundation commit `ad8d514ff2133dab248a5910d071440407e95c7f` passed
[hosted checks](https://github.com/tesserix/aws-foundation/actions/runs/47976000147):
11 mocked Terraform cases and nine ownership-verifier cases. The exact saved
metadata plan was applied through the dev SSO profile: five SSM String creates,
zero changes and zero deletions. The post-apply plan returned exit code 0 with
no changes. Its remote state was verified versioned and encrypted with the
existing state KMS key. Physical RDS ownership remains with SST; the live
verifier returns `released=false`.

Mark8ly commit `ff9eccc8b70e0792222d38aea3de25ae4c8c5aa4` passed its six
preview-summary tests, then the [hosted SST preview](https://github.com/tesserix/mark8ly/actions/runs/47976588577)
correctly failed with `unsafe=true`. It reads the existing DB/instance but would
delete the old managed secret/version, password generator, subnet and parameter
groups if deployed before state release. No deployment occurred. This is
evidence that the guard stops an unsafe transition, not a successful reference
handoff. State-only release, source persistence and foundation adoption remain
pending named approval and a fresh safe hosted preview.

## Focused checks

The `Shared development Postgres` workflow runs formatting/validation and mocked
Terraform controls for all three stacks, plus nine shell-verifier cases. The
shell tests exercise release/multiple-owner/missing-state/parse/read/size failures
and verify that sensitive sentinel values never enter output. AWS provider
packages are locked for macOS ARM and Linux AMD64. The AWS and external providers
are mocked; no credential or cloud write is required in that workflow.

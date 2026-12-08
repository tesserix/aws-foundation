# Current status

The shared environment is live for Mark8ly and Roamie. After the legacy
Helivanta retirement, the owner requested a fresh Helivanta application on this
same VPC/RDS. Its isolated client group and eight-connection budget prepare
that migration; they do not establish application readiness. The legacy VPC
and both old RDS instances remain deleted. See [current ownership](../README.md).
The remaining text records the original creation/capacity sequence.

# Parallel shared development environment

The owner changed the migration plan on 8 December 2026: create a new complete
VPC and one new shared RDS for Roamie and Mark8ly, and keep the
existing Mark8ly environment running until the new environment works. This
supersedes using the original RDS as the final shared target. The owner subsequently approved retiring old Mark8ly development resources
after the new services and URLs pass verification. See
[the retirement record](../postgres/RETIREMENT.md). Production remains outside
scope, and the old network must retain any remaining Helivanta dependency.

## Ownership and boundaries

This foundation stack owns the new `development-shared` VPC (`10.40.0.0/16`),
three private and three public subnets, one auto-healing fck-nat instance, an S3
endpoint, the private encrypted `development-shared-postgres` instance, scoped
product client groups and non-secret metadata. It uses its own encrypted state
key `platform/development/parallel.tfstate` in the retained foundation backend.
Products reference these resources; product teardown cannot own or remove them.

Metadata is published under `/platform/development-next/network/*` and
`/platform/development-next/postgres/*`, including one client group per product.
The existing `/platform/network/*` and `/platform/postgres/*` parameters remain
bound to the old environment. Building this stack does not change existing
application endpoints, VPCs, database connections, identity pools or DNS.

The owner requires minimum dev sizing: one `db.t4g.micro`, 20 GiB allocated
and maximum storage, no replica/Multi-AZ, and one `t4g.nano` NAT. Storage does
not grow automatically; larger capacity requires a separately reviewed change.

One RDS is shared physically. Each product retains its own logical database,
restricted runtime/migration roles and scoped credentials. Initial runtime
connection budgets are Mark8ly 20 and Roamie 8. Enforce these caps
in the application stacks and verify the actual server connection limit before
starting traffic. The master credential is managed by RDS/Secrets Manager;
only bootstrap tasks may read it. Runtime roles must not inherit master rights.

The source is the retained `development-dbinstance`, immutable resource ID
`db-INTIDZYQMZQ65HSYHGPVRMOYII`, in `vpc-00fc458c02b82ce74`. Its previously
approved in-place rename finished before the parallel strategy was requested.
Its three Mark8ly DSNs were refreshed without changing credentials, and both
existing API Lambdas returned readiness 200. Keep that source running; do not
rename it again, remove its data or reuse its Terraform state for this target.

## Seed and validation sequence

1. Capture source identity, recovery state and a fresh encrypted manual snapshot.
   Tag it with the verified immutable `source-resource-id`; pass its exact name
   as `seed_snapshot_identifier`. The stack rejects another account/source,
   wrong engine/port, unencrypted snapshots and unfinished snapshots. The read-only
   provenance verifier checks the snapshot’s AWS-recorded immutable source ID;
   future plans do not require the old database to remain alive.
2. Run the local Terraform tests, format/validation and a saved real plan. The
   reviewed creation plan must contain no update, deletion or replacement of an
   existing source resource. Apply only the new stack; record its new resource
   ID, VPC, endpoint, managed-secret ARN and actual server connection limit.
3. Restore the Mark8ly seed into the new RDS. Verify product CONNECT/table/role
   denial on the new copy before adding other products. Initialize Roamie's
   separate development database; no GCP production data copy is authorized.
   Inspect Helivanta's development source and copy only its approved dev dataset
   into its own database, preserving ownership, tenant RLS and migration history.
4. Deploy product runtimes into the new VPC with the new contract, bounded pools,
   dev recipients and scoped identity. Use separate preview endpoints for
   Mark8ly so the existing dev endpoint and runtime remain available. Preserve
   user identity/provider relationships; do not substitute empty identity pools.
   Roamie's AI-dependent flows remain deferred on GCP/Vertex.
5. Verify TLS, real readiness, sign-in, unauthorized/foreign-scope denial,
   application journeys, workers, storage, outbound allowlists and database
   isolation. A healthy infrastructure plan is not application acceptance.

A snapshot is a point-in-time seed: writes made to the old environment afterward
are not synchronized automatically. Before final cutover, prepare a bounded
write-freeze/final-copy and reconciliation plan with recovery evidence. Obtain
approval for the named final data replay and any hard-to-recover action, then
verify data and application behavior before moving dev DNS/aliases. Never permit
divergent writes to be silently discarded. Retain the old stack and recovery
material until its separately named retirement is approved.

Local development builds/tests/runs and direct dev pushes/deployments are
owner-authorized. Keep the checked-in source, exact images and live target
consistent. Production rollout, deletion, replacement, rotation and rollback
retain their specific approval requirements.

## Initial capacity recovery

The first create applied the new VPC/network but AWS rejected RDS in the a/b
subnet set and temporarily lacked NAT nano capacity in zone a. The NAT ASG then
recovered automatically with one healthy nano instance. Its failed-create marker
was reconciled only after capturing remote state and verifying the exact new VPC,
instance type and healthy desired count. No AWS resource was replaced.

The network appends zone c without changing a/b subnet indexes, and the new RDS
is explicitly placed in c according to AWS's capacity response. Existing subnet,
NAT and old-environment resources are retained. Review the follow-up plan for
zero deletion/replacement before resuming creation.

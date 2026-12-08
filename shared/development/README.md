# Shared AWS development infrastructure

Account `737498657979`, region `ap-south-1`.

| Owner | Active responsibility |
|---|---|
| `parallel/` | New shared VPC `vpc-0bdd0f13b1cb22fdd`, private RDS `development-shared-postgres`, one nano NAT, scoped Mark8ly/Roamie/Helivanta clients |
| `postgres-contract/` | Canonical `/platform/network/*` and `/platform/postgres/*` metadata, referencing the new shared environment |
| `postgres/` | Legacy Mark8ly recovery snapshot/master-secret references; no live database/network |
| `../../state/development/` | Shared encrypted/versioned state backend and state KMS key |

Mark8ly and Roamie use one `db.t4g.micro`, 20 GiB, single-AZ RDS and one
`t4g.nano` NAT. Logical databases and runtime credentials remain isolated.
Connection budgets are Mark8ly 20, Roamie 8, and Helivanta 8; the measured PostgreSQL limit
is 79 with three superuser-reserved connections. The next namespace
`/platform/development-next/*` remains available to existing product stacks;
the canonical names now resolve to the same shared service.

The owner explicitly approved deleting both legacy Mark8ly and Helivanta AWS
development resources and waived seller sign-in testing. The old RDS instances
`development-dbinstance` and `helivanta-development`, old VPC
`vpc-00fc458c02b82ce74`, its NAT/ASG/interfaces/security groups/subnets/routes,
and old private namespace were removed. Helivanta's empty buckets, repositories,
log groups and public dev DNS were retired through their owning Terraform states.
The product bootstrap duplicate and unused runtime declarations were removed.

[Recovery and exact source/target IDs](postgres/RETIREMENT.md) are retained.
The shared state backend and snapshot decryption keys remain protected.
The old management state bucket denied access to the development identity;
`accounts/main.tf` contains an explicit `removed` block with `destroy=false`
so its next authorized management-state apply forgets the manually retired
network records. The canonical network parameters were adopted into the dev
contract state; the retired management module cannot delete or recreate them.

Product runtime and normal delivery belong to each product repository. Local
builds/tests and direct verified development pushes/deployments are authorized;
run affected checks and record the source/images and live results. Production
and named destructive operations retain their own authorization boundaries.


## Helivanta reactivation

After retirement completed, the owner requested a fresh Helivanta development
application on the shared VPC/RDS, with its own Lambda and `dev.helivanta.app`.
This authorizes a new scoped client allocation and isolated logical database;
retain the old recovery assets and do not recreate a dedicated RDS or network.
Client allocation is infrastructure preparation, not application acceptance.

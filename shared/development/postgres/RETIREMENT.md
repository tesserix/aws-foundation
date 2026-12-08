# Legacy Mark8ly development retirement

The owner explicitly requested moving Mark8ly to the new shared VPC/RDS,
verifying services and URLs, then deleting its old infrastructure and updating
Terraform. On 8 December the owner confirmed that seller sign-in testing is
not required for this cutover.

Source: account `737498657979`, `ap-south-1`, RDS `development-dbinstance`,
immutable ID `db-INTIDZYQMZQ65HSYHGPVRMOYII`, VPC `vpc-00fc458c02b82ce74`.
Target: `development-shared-postgres`, `db-3JVMXNZ43HN2PRVLUOVJWQSAQU`,
VPC `vpc-0bdd0f13b1cb22fdd`.

The final data copy reconciled 147 tables / 3,830 rows, content digests,
sequences, and cross-product CONNECT restrictions. Both API Lambdas passed
signed health/readiness and authorization checks on the new VPC. The one
0.25 vCPU / 0.5 GiB worker is private and healthy. All four storefronts return
200; each admin redirects to its dev login form, which returns 200. Public
health endpoints and an existing media object through the CDN passed.
Cognito pools, provider credentials, application encryption keys and S3 buckets
were preserved. Google authorization reached the callback and correctly
rejected an account without an existing seller; no user was created or reset.

The old APIs/workers were stopped before the final copy, and its application
role remains NOLOGIN. New runtime credentials changed hostname only.

Recovery captures are private under:
`~/.local/state/tesserix-parallel-dev/2026-12-08/mark8ly-cutover/`.
Encrypted source snapshot `development-mark8ly-final-20261208-091721` is
available and its AWS immutable source ID was checked. Terraform also creates
`development-mark8ly-retired-20261208` on final deletion. Preserve KMS key
`d5896e6c-7fa7-4b2f-98b9-623987559fc9`: the new RDS and snapshots require it.
Keep the legacy master secret for snapshot recovery; do not rotate it.
A future approved restore must restore application LOGIN explicitly because the
snapshot intentionally includes the source write fence.

Retirement is two steps: apply a reviewed update disabling deletion protection
on this exact legacy instance while retaining prevent_destroy; then remove its
Terraform declaration/import/discovery and apply a reviewed deletion plan.
Never destroy `accounts/` or `shared/development/parallel/`.

The old VPC also contains `helivanta-development` RDS,
`db-WCLJA66UK636ITMBQ23MAFBO5M`. Do not delete the old VPC or its NAT while
that dependency remains. Remove legacy product SGs/namespaces only after RDS
and ENI references are gone. Keep normal dev delivery represented in the
Mark8ly SST stack and the active source-checked GitHub workflow.


## Completion

Both legacy RDS instances and their platform resources were deleted. The old
VPC/NAT/ASG/interfaces/security groups/subnets/routes/private namespace were
removed using the owner-authorized manual fallback, with captures under
`~/.local/state/tesserix-parallel-dev/2026-12-08/network-retirement/`.
The obsolete management network module has an explicit state-forget tombstone;
management backend access returned 403, so its stale records are removed on the
next authorized management apply. Canonical metadata is now owned by the dev
contract stack and points at the new shared environment. Recovery snapshots,
required keys and the shared state backend remain retained deliberately.

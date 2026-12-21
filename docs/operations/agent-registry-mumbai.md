# Mumbai agent registry

The registry and gateway run as separate services on one Platform ECS cluster
in account 916521377677, ap-south-1. The service is disabled until the
`registry` object is supplied to the Solo stack. The registry has no model
task role. Only its execution role reads the registry secret.

## Data and recovery

Use the existing private Platform RDS instance. Keep its subnet group and
14-day backup policy intact. The dedicated database is `agentic_registry_db`.
The login `agentic_registry` has DML access to the registry schema. ECS
must run with migrations disabled. The initial schema comes from
`internal/store/postgres.go` constant `schemaSQL` in tesserix/agentic-registry
at ae12d7ecc68bb4ffcc3ae0e92e3e6c4e545e013f. Apply future changes separately
with a reviewed migration. Vector search is optional and stays off.

The login allows six connections, two per replica plus deployment headroom.
Monitor free memory, connections, CPU credits and latency on the shared
single-AZ micro instance. Two tasks do not protect against a database outage.

On 2026-12-21 the initial import used ai-agents de95bb7773b55358a237b68d43bf652ea9547179
and Roamie travel MCP 4d80d899e9a4c77ff05732d51f37a19eed2a7f80. The reviewed
manifests yielded 16 agents, 10 skills, one tool and one MCP server.
This is a new signing identity. Verify the public key through a trusted path
before enrolling clients. Historical signatures and revisions were not restored.
Preserve the signing key and database backups independently of deployments.

## Deployment

1. Plan shared/platform first. Review the adoption of the bootstrapped immutable image repositories,
   registry client security group, database ingress and connection budget.
   Stop on database replacement or any unexpected deletion. Verify the RDS
   subnets still occupy 10.30.10.0/24 and 10.30.11.0/24.
2. Scan the linux/amd64 registry image and promote its digest into Platform
   ECR. Verify the issuer and registry audience against the current identity
   provider. Require an issued regional certificate covering both registry names.
3. Supply `registry.image`, `registry.certificate_arn`, `registry.secret_arn`
   and the dedicated `registry.postgres_client_sg` from the Platform SSM
   client parameter. Use Secrets Manager reference `platform/agentic-registry`
   with DATABASE_URL, SIGNING_PRIVATE_KEY and AUTH_DEPLOY_KEYS. Only
   tenant-bound digests belong in AUTH_DEPLOY_KEYS. Never store values in Git.
4. Keep `enable_github_ingress` false. Verify the four /26 workload subnets
   in 10.30.30.0 through 10.30.33.0 are unused before applying. Each service
   has its own pair in zones a and b, with existing private routes.
5. Probe the ALB with the expected TLS names. Confirm two healthy registry
   targets, signed reads across all tenants, rejected anonymous writes,
   rejected wrong workflow and tenant keys, and blocked metrics. Check
   https://aregistry.tesserix.app/ and the catalog using approved egress.
6. Only after acceptance enable the dedicated 8443 listener security group
   for GitHub runners. Keep 443 restricted. Use DNS-only TLS for
   https://publish-aregistry.tesserix.app:8443/v0/apply. Verify the new origin
   before merging the publisher change. The listener accepts only POST
   with a verified GitHub bearer token from the main ai-agents publish workflow.
   The registry separately verifies the tenant key. The GitHub secret names
   are MUMBAI_REGISTRY_KORA_DEPLOY_KEY, MUMBAI_REGISTRY_SRE_DEPLOY_KEY
   and MUMBAI_REGISTRY_ROAMIE_DEPLOY_KEY. SRE publishes to tenant tesserix.
7. Check the main publish job and confirm the catalog count and signatures
   through the final TLS origin. Keep the old GitHub secrets untouched.

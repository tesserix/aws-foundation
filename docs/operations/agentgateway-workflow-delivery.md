# Platform gateway delivery

The approved target is one shared platform ECS service in Mumbai. The GitHub
environment names `production-plan` and `production` designate approval gates.
The AWS account for both is **916521377677**. Do not use either product account,
the Sydney SCP exception or a product deployment role.

## Readiness

1. Use the Platform-only versioned bucket tesserix-agent-state-916521377677
   managed by the tesserix-agent-state CloudFormation stack in Mumbai.
   Only the new Solo and GCP federation roots use this bucket. Never copy
   the shared Platform database or legacy gateway state into these keys.
   Use `python3 scripts/agentgateway-preflight.py --profile <deployment-profile> --auth-mode direct`.
   Verify the dedicated
   platform gateway role, Mumbai ECS inventory, state bucket and Google project
   `tesseracthub-480811` (849928263410). Read access alone does not establish
   write access, entitlement or connectivity.
2. As in Mark8ly, read `/platform/network/vpc-id` and
   `/platform/network/private-subnet-ids` directly from SSM in the owning
   account. For this stack that account is platform. Only the public subnets
   need explicit input from `module.network_platform.public_subnet_ids`.
   Verify the platform VPC (10.30.0.0/16) and two distinct Mumbai AZs. Check HTTPS egress, NAT
   redundancy and Bedrock model availability in the platform account. Confirm
   the selected model supports regional invocation without inference profiles.
3. Plan the immutable ECR repository in `shared/platform`. Review for unrelated
   changes before provisioning. Build the ARM64 adapter from
   `shared/agentgateway/runtime/Dockerfile.solo` with that runtime directory
   as context. Scan and publish in the platform repository `agentgateway-adapter`.
   Pin the ECR digest. Require an issued Mumbai ACM certificate covering
   `agentgateway.tesserix.app`, and restrict ingress to approved probe /32s.
4. Verify the Platform Cognito stack and Google redirect as described in
   [the identity runbook](../../shared/agentgateway/identity/README.md).
   Use the browser client only for ALB login and separate client IDs for machine access.
5. Use main-only environment protection and an independent production reviewer.
   Supply environment-specific `AGENTGATEWAY_ROLES` maps keyed by `gcp` and
   `gateway` for least-privilege platform OIDC plan and deployment roles with
   state access. Set `AGENTGATEWAY_GCP_PROVIDER` and environment-specific
   `AGENTGATEWAY_GCP_SERVICE_ACCOUNT` for GCP. The encrypted artifact requires
   the existing `AGENTGATEWAY_PLAN_ENCRYPTION_KEY` secret in both environments.
6. Repository variable `AGENTGATEWAY_CONFIG` must have a `gcp` object and a
   `gateway` object containing all [Solo variables](../../shared/agentgateway/solo/variables.tf).
   Map consumer names to unique machine client IDs. Never use synthetic fixtures.

## Release and acceptance

Run **Deploy shared agent gateway** first for `gcp`, then for `gateway`. Start
with plan only. Review each plan and apply only with the exact
`<stack> <main-commit-sha>` authorization and an independent environment review.
The workflow encrypts the saved plan and verifies its hashes, commit and run ID
before applying. Stop on any unexpected replacement or deletion. The GCP stack
must trust only the platform Vertex task role. The ECS stack owns both containers
in one service and starts two private tasks. Neither stack changes public DNS.

Use the ALB probe origin with TLS SNI and Host set to agentgateway.tesserix.app.
Require two healthy targets, Google sign-in at the root, 401 for missing or invalid tokens,
403 for an unauthorized client, 429 at quota and independent capacity for a
second client. Send tiny synthetic prompts through both aliases. Verify model
IDs, Mumbai region, output limits, usage, Google credential refresh and no
credential disclosure. Never test with customer documents. Confirm content
controls, alarms, eligible consumer egress addresses and access to the final
origin before opening customer traffic.

Only after acceptance, capture the existing Cloudflare record and proxy mode
in approved restricted storage. Use the DNS owner's reviewed change to point
the hostname to the platform ALB. Preserve the previous record for recovery.
Re-run both authenticated calls via public DNS. No automatic rollback.

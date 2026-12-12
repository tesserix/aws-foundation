# Shared gateway implementation evidence — 12 December 2026

## Scope and state

The owner selected a Sydney managed gateway and a narrowly scoped SCP exception
**for review**, requested Terraform automation, consistent tags and enabled
operational/safety controls. The [R&D document](../rnd/agentgateway-aws-gcp-2026-12-12.md)
was merged in [PR #14](https://github.com/tesserix/aws-foundation/pull/14), merge
commit `a86a1c1d27a12bf9bb7e7fb3ec19295b6f488906`.

The implementation lives in `shared/agentgateway`, its bootstrap/GCP/DNS stacks,
the consumer endpoint module, and the optional organization policy/billing tag
changes. It was prepared in an isolated worktree based on current `origin/main`;
the user's other checkout and Common Ground edits were preserved.

**Implemented locally, not deployed or runtime verified.** No `terraform apply`,
production DNS change, live database migration, provider inference invocation,
credential rotation, organization-policy mutation, GKE retirement or deletion
was performed. A merge does not authorize any of those actions.

## Checks actually run

- `terraform init -backend=false -input=false` initialized the new stacks with
  locked AWS 6.75.0, Google 8.12.0, Cloudflare 5.12.0 and archive providers.
- `terraform fmt -check -recursive`, `terraform validate -no-color` and
  `terraform test -no-color` were run for `org`, `shared/agentgateway`,
  `shared/agentgateway/bootstrap`, `shared/agentgateway/gcp`,
  `shared/agentgateway/dns` and `modules/agentgateway-consumer`.
- The passing Terraform suites cover authenticated explicit clients, ENFORCE,
  required Vertex identity, keyless AU Vertex configuration, five guardrails,
  client isolation, approved regional model resources, safe fallback triggers,
  domain activation prerequisites, exact deployment trust/boundary, exact GCP
  role binding, scoped Sydney SCPs, certificate-only DNS behavior and private
  endpoint account/network constraints. These are **mocked plans**, not cloud
  deployment or AWS policy-evaluation evidence.
- `npm test` passed 14 runtime checks. They exercise invalid/oversized requests,
  model/output bounds, credential replacement, sanitized provider failures,
  auth errors excluded from fallback, no model-request replay, signed Google
  federation subject generation using renewed AWS session credentials,
  deterministic custom-resource identities, owned updates/deletes, and actual
  pinned AWS SDK serialization of extended policies/model fallback fields.
- `npm run build` bundled both Node 24 Lambda handlers successfully.
- `npm audit --omit=dev` reported zero vulnerabilities.
- `python3 -m unittest discover -s scripts -p 'test_agentgateway_*.py'` passed
  two preflight identity-boundary checks.
- `git diff --check` passed.

Tests were written before implementation for the adapter/control contracts;
initial runs failed for missing implementations, followed by passing checks.
Federation signing had its own missing-export failure before implementation.
No tests were skipped to obtain green results. Representative live acceptance
requires usable scoped credentials and a separately approved production plan.

## Hosted CI availability

[PR #15](https://github.com/tesserix/aws-foundation/pull/15) triggered
[Actions run 48952069166](https://github.com/tesserix/aws-foundation/actions/runs/48952069166).
All seven Actions jobs failed **before any steps started**. GitHub's check
annotation says: “The job was not started because recent account payments have
failed or your spending limit needs to be increased.” No runner logs exist for
these jobs. This is a hosted execution/billing blocker, not a passing CI result
or an observed application/test failure. The local results above remain the
available execution evidence. GitGuardian completed successfully and found no
secrets in the implementation commit. No billing setting or CI check status was
changed to bypass this restriction.

## Read-only cloud observations

`python3 scripts/agentgateway-preflight.py --profile tesserix-production` exited
nonzero as designed. Its sanitized [report](agentgateway-preflight-2026-12-12.json)
confirms the correct production AWS account but no dedicated deployment role,
no Sydney gateway read access, and no GCP project/federation discovery access.

Earlier read-only calls established:

- Production account `838547582458`, Mumbai `ap-south-1`; usable ReadOnly SSO.
  The production and management operations profiles returned `No access`.
- Sydney AgentCore and EC2 discovery were explicitly denied by existing SCP
  `p-yu8z4yln`. No attempt was made to bypass that deny.
- Active GCP identity `admtesserix@gmail.com`, project `tesseracthub-480811`;
  project description and workload-identity-pool listing were denied.
- Production us-east-1 ACM listing contains an issued `mark8ly.com` certificate,
  not a certificate for `agentgateway.tesserix.app`. The DNS stack therefore
  prepares a separately retained certificate and validation flow.
- Production CloudFront WAF exists at
  `arn:aws:wafv2:us-east-1:838547582458:global/webacl/prod-cloudfront/139d394f-9597-49ac-b685-ed28817eb37e`.
  Its current block/count behavior was not established by listing its ARN.
- The old public domain returned Cloudflare 530 / error 1033. Live GKE API
  discovery timed out. Source configuration was inspected without accessing
  secret values or dumping live databases.

## Release gates still open

1. Establish approved AWS bootstrap/deployment and GCP deployment identities;
   capture current policies/state and generate real saved plans, including root
   SCP attachment quota and existing policy drift. No authenticated production
   write plan is claimed in this evidence.
2. Review/approve the named IAM, scoped SCP and GCP changes before production
   execution. Validate the new policy dialect against real target schemas and
   prove guardrail failures deny requests. Local SDK serialization alone is not
   server-side policy validation.
3. Verify Sydney Bedrock Mantle/AgentCore support, exact usable model/profile
   resources, entitlement, quota and destination regions. The checked Mumbai
   catalog is not evidence of Sydney model availability. Verify Vertex regional
   model availability and real credential exchange/renewal beyond token expiry.
4. Provision/verify distinct real product/environment machine clients and
   their token claims in the existing identity owner. Check actual per-client
   quota attribution, fairness and the documented rate-limit fail-open behavior.
5. Verify streaming, cancellation, output policy paths, optional tools/structured
   outputs, safe fallback and unknown-billing outcomes with synthetic data.
   CloudFront is a global edge; a Sydney origin is not by itself an AU-only data
   processing/compliance guarantee.
6. Verify metadata-only accounting/usage export requirements, cost attribution
   and provider billing reconciliation. The source does not migrate the Solo
   writable console, existing PostgreSQL request history or virtual-key ledger
   into AgentCore. Preserve those records and their independently recoverable
   backups until a separately reviewed migration/retention decision.
7. Validate ACM/domain/WAF behavior and capture the existing DNS record before
   the separately approved import/update of `agentgateway.tesserix.app`.
   Onboard each actual application after reopening and verify its authorized
   persisted result. Registry/Zitadel/GKE-dependent services are not magically
   retired by switching the gateway hostname.

The operator runbook distinguishes these gates from source verification and
lists which flags remain deliberately disabled until their prerequisite proof.

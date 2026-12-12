# Shared gateway delivery through GitHub Actions

The production entry point is **Deploy shared agent gateway**
(`.github/workflows/agentgateway-deploy.yml`). Local AWS console login is not a
prerequisite or a fallback deployment route. Validation uses the existing shared
gateway workflow at the same commit. This document describes intended delivery;
no successful production execution has been observed.

## One stack per reviewed change

Dispatch from `main`, choose a stack, and leave `apply=false` for a plan-only run.
Order: `bootstrap`, `organization` (Sydney SCP), `gcp`, `certificate`, `gateway`,
then `dns-cutover` after runtime acceptance. Organization applies plan the entire
existing organization stack: review every listed action, including unrelated drift.
Do not approve unexpected account/policy changes. There is no automatic SCP or DNS
cutover as part of an ordinary gateway deployment.

For apply, dispatch a **new run** with `apply=true` and authorization exactly
`<stack> <full main source commit SHA>`. This run creates a fresh plan, then pauses
at the `production` environment. Review that run's actions and encrypted saved
plan before approving. The plan-only artifact from an earlier run cannot be applied
by a later run. Deletions/replacements require explicit approval for those named
resources; the authorization text alone does not grant it. Decline unexpected
changes and generate a new plan after changing source/configuration.

The apply job restores the original Lambda ZIPs, verifies their SHA-256 digests and
the plan's stack/commit/run identity, and applies the binary saved plan without
replanning. Terraform rejects stale state. Runs are serialized across all stacks;
there is no automatic apply retry or rollback. Rerun the whole workflow to generate
a new reviewable plan after failure, rather than rerunning an apply job alone.

## GitHub configuration and identity prerequisites

Both `production-plan` and `production` must allow **only branch `main`**.
`production` must have required reviewers. Apply checks the live environment
protection rules before obtaining cloud credentials, in both plan and apply jobs.
If the GitHub plan cannot support required reviewers for this private repository,
apply intentionally fails closed. Do not replace the reviewer rule with an
unprotected variable or manual command. The workflow token needs Actions read to
inspect these environment rules; an API denial also prevents apply.

Set the following nonsecret Actions variables:

| Variable | Scope | Value |
| --- | --- | --- |
| `AGENTGATEWAY_CONFIG` | Repository | JSON object mapping each enabled stack name to its complete Terraform variables object; no credentials |
| `AGENTGATEWAY_ROLES` | Each environment | JSON map of stack names to exact approved AWS role ARNs; read/plan roles in `production-plan`, write roles in `production` |
| `AGENTGATEWAY_GCP_PROVIDER` | Repository | Verified GitHub Workload Identity Provider resource name |
| `AGENTGATEWAY_GCP_SERVICE_ACCOUNT` | Each environment | Approved environment-specific GCP CI service-account email |

A minimal **configuration example**, not production model/client metadata:

```json
{"bootstrap":{"enable_github_deployment":true},"gcp":{}}
```

Copy verified client IDs, approved regional model IDs, certificate output, and
Vertex output into the gateway configuration. Do not copy the placeholder example
as a production configuration. The workflow pins gateway/certificate authentication
to `direct`, bootstrap to `member`, and certificate/cutover flags to the selected
stack. The organization configuration must explicitly select the reviewed Sydney
exception; the workflow does not silently enable it.

Each AWS CI role needs GitHub OIDC trust for this repository's immutable subject:

- Plan: `repo:tesserix@263674381/aws-foundation@1487723365:environment:production-plan`
- Apply: `repo:tesserix@263674381/aws-foundation@1487723365:environment:production`

Audience is `sts.amazonaws.com`. Member stack roles are in production account
`838547582458`; organization roles are in management account `329930151578`.
STS and the S3 backend use Mumbai `ap-south-1`; gateway resources use Sydney
`ap-southeast-2`, certificates use `us-east-1`. The existing management-owned state
bucket is `tesserix-tfstate-329930151578`. Each role needs its exact state key,
lockfile access and bucket/KMS authorization. Plan roles may write only lockfiles,
not Terraform state or production infrastructure. A plan needs Get/List/Describe
access to every resource/data source it refreshes. Organization plan roles also
need approved Organizations read permissions.

**Bootstrap cannot create the identity that is running it.** An already approved
foundation CI identity must establish the initial plan and bootstrap-write trust
and state permissions. The existing product `github-deploy` roles do not trust this
repository and must not be borrowed. The bootstrap stack currently creates only
the gateway apply role when enabled; it does not create plan, organization, or
GCP-bootstrap CI identities. Those remain explicit identity-foundation prerequisites.
The existing Sydney SCP exception is scoped to four named gateway roles; any
separate Sydney plan role needs its own reviewed exact-role exception. Do not
broaden it to all CI or account principals.

GCP identities must trust the exact repository/environment through the existing
GitHub WIF provider and have stack-specific permissions. The existing
`terraform-github` SA has no observed SA-level WIF impersonation grant and cannot
be presumed usable. GCP IAM/API/custom-role creation needs approved bootstrap
permissions. Model invocation roles are separate from Terraform identities.

Certificate and DNS workflows fetch the retained `prod-cloudflare-api-token` from
Secret Manager in `tesseracthub-480811` using GCP federation. The DNS CI identity
needs `secretmanager.versions.access` on that secret only. The token is masked and
passed in memory/environment; no token value is committed or stored as a new
GitHub secret. Do not rotate or migrate the retained credential incidentally.

## Plan handling and verification

The repository is public. Binary Terraform plans can contain sensitive
configuration/state, so the workflow encrypts the plan and Lambda ZIP bundle with
GnuPG AES-256 before artifact upload. The artifact expires after one day.
`AGENTGATEWAY_PLAN_ENCRYPTION_KEY` is a randomly generated repository Actions secret;
only trusted workflow runs receive it. Never upload the plaintext bundle. Public
readers can download only ciphertext. Reviewers need authorized key access to decrypt
the plan; never publish the key or decrypted contents. Job summaries list resource addresses and actions, omitting
values. Raw Terraform output and JSON are not published; logs remain temporary
on the ephemeral runner. Review decrypted plan values only on an authorized
machine with Terraform 1.15.5; never attach a rendered plan to a public issue.

After each approved apply, verify cloud resource status and permissions read-only.
After gateway apply, separately verify JWT rejection, per-client budgets, enforced
guardrails, Bedrock streaming, Vertex federation/streaming, and telemetry without
payloads. Before DNS replacement capture the current record and verify the target
with a valid certificate. Source validation or a successful Terraform apply alone
is not end-to-end gateway acceptance.

## Observed blockers on 2026-12-12

- Actions runner startup was blocked by failed payments/spending-limit restrictions.
- GitHub returned HTTP 422 when setting required production reviewers: the current
  billing plan does not support that protection rule for this repository.
- Gateway deploy role does not yet exist; foundation CI bootstrap trust and state
  access remain unconfigured. No environment role maps have been invented.
- Sydney remains denied by the existing SCP pending the reviewed narrow exception.
- Production client/model metadata and GCP CI trust/permissions remain prerequisites.

No live cloud resources, SCP, DNS, or gateway traffic were changed by adding this
workflow. Environment main-only restrictions were configured through the GitHub API.

## Public repository update, 2026-12-12

The owner explicitly authorized public visibility. A redacted full-history Gitleaks
scan reported one generic-key finding; inspection identified it as a KMS key UUID
identifier, not key material. The repository was made public and required reviewer
Sam123ben was successfully configured on the main-only production environment.
The earlier private-plan reviewer limitation is resolved. Workflow plan artifacts
are now encrypted before upload; the original billing and CI bootstrap restrictions
must be checked against the latest workflow run rather than assumed resolved.

## Bootstrap plan diagnosis, 2026-12-12

Run `48956130733`, job `150574742914`, failed in `configure`, before AWS OIDC or
Terraform: both `CONFIG` and `ROLES` were empty. All seven preceding validation
jobs passed. This was not a Terraform plan failure or provider build regression.

The repository now has nonsecret `AGENTGATEWAY_CONFIG` entries for bootstrap
(`enable_github_deployment=true`) and GCP, plus the verified GCP provider resource
name. This is desired configuration, not approval to apply IAM changes.
Gateway client/model metadata remains intentionally unset.

Read-only production discovery confirms the active principal is
`AWSReservedSSO_ReadOnly_8dc56911406407ca` in account `838547582458`. Its only live
GitHub OIDC role, `github-deploy`, trusts Mark8ly and yes-hospital subjects, not
aws-foundation. Management/production operator profiles return `No access`.
There is no authenticated, authorized foundation CI principal available here to
create the initial identity. No product trust or administrator role was borrowed.

Required initial handoff to the foundation IAM/state owner:

1. Provision an approved bootstrap **plan** role in production, trusting exactly
   `repo:tesserix@263674381/aws-foundation@1487723365:environment:production-plan`,
   audience `sts.amazonaws.com`. Grant read access to the bootstrap IAM
   role/policy resources and the bootstrap state object only, with lockfile writes.
2. Permit that role in the management-owned state bucket policy (and its KMS key
   policy if applicable), for `shared/agentgateway/bootstrap.tfstate` and its
   `.tflock`, without broadening access to other stacks' state.
3. Set `production-plan` environment `AGENTGATEWAY_ROLES` to
   `{"bootstrap":"<verified existing role ARN>"}`. Do not set an invented ARN or
   the product `github-deploy` role to make the configuration check pass.
4. Dispatch bootstrap with `apply=false`. Only after its real plan exists,
   separately approve named IAM changes and configure the protected bootstrap
   apply identity. All subsequent delivery remains in GitHub Actions.

GitHub administrator permission alone cannot create AWS IAM trust. Re-running
without this initial identity will fail before cloud authentication. The workflow
now reports the missing variable/stack/account in logs and its job summary,
without printing configuration values.

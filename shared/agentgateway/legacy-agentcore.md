> Historical design only. Do not deploy the Sydney stacks. See [platform gateway](README.md).

# Shared production AI gateway

One managed AWS AgentCore Gateway serves development, platform and production.
Its owner is foundation, not a product runtime. The selected deployment is
production account **838547582458 / ap-southeast-2 (Sydney)**, with Vertex in
**tesseracthub-480811 / australia-southeast1**. No EKS, GKE, ECS, ALB, dedicated
PostgreSQL or Valkey instance is required by this new gateway path.

**Status: source implemented and locally checked; not deployed or runtime accepted.**
Read the [R&D study](../../docs/rnd/agentgateway-aws-gcp-2026-12-12.md) and
[verification record](../../docs/verification/agentgateway-2026-12-12.md).
The configured AWS production identity is ReadOnly and Sydney remains denied by
the existing SCP. Follow-up discovery verified the existing GCP operator
`unidevidp@gmail.com` has project access; the helper selects it explicitly.
See [production-pattern alignment](../../docs/verification/agentgateway-production-patterns-2026-12-12.md).

## Components and ownership

| Path | Owns |
| --- | --- |
| `../../org/agentgateway-sydney.tf` | Reviewed optional exception for four exact production IAM roles; preserves the rest of the regional restrictions |
| `bootstrap/` | Dedicated deployment role, exact trust and workload permission boundary; separate state |
| `gcp/` | Dedicated service account, predict-only custom role and exact AWS-role federation; separate state |
| This stack | Authenticated inference gateway, enforced policy engine, native guardrails, per-client limits, Vertex adapter, CloudFront and non-secret SSM contract |
| `dns/` | Retained ACM certificate and DNS validation; production DNS import/cutover is a separate disabled-by-default step |
| `../../modules/agentgateway-consumer` | Optional same-region, per-VPC PrivateLink endpoint with named caller groups and exact gateway policy |
| Existing identity owner | Zitadel machine clients, their audience/grants, secret delivery and revocation |
| Existing Registry / GKE owners | Old route inventory, writable Solo console, virtual-key/history preservation and separately approved retirement |

The current Terraform AWS provider supports inference targets but not the newer
`definition.policy` guardrail dialect, model-fallback rule fields or rate limits.
`runtime/control.mjs` is a bounded CloudFormation custom-resource adapter for
those gaps. Terraform owns the stacks and Lambda artifact; CloudFormation owns
the physical policy/limit/rule IDs. Creates use stable retry tokens, updates
retain ownership, deletion targets only the owned ID, and already-absent deletes
succeed. The initial permit depends on all five guardrails and the caller limits.
The gateway starts with `ENFORCE` and no permit, so initial provisioning is closed.
There is no unchecked `local-exec` or background mutation process.

## Defaults and options

| Setting | Default / behavior |
| --- | --- |
| Policy enforcement | Always `ENFORCE`; no production bypass switch |
| `deployment_auth_mode` | `foundation`: existing management → production member → scoped gateway role; `member` and already-authenticated `direct` modes are explicit alternatives |
| Inbound identity | Zitadel JWT issuer/audience and explicit distinct machine-client allowlist |
| Input checks | Harmful content and prompt injection/jailbreak checks |
| Sensitive data | Input/output email, phone, payment-card and AWS-credential redaction |
| Output checks | Native streaming content checks and redaction |
| Quotas | Per-client RPM and TPM; unknown client bucket is zero |
| Output bounds | Every permitted request must supply `max_tokens` between 1 and 4096 by default; configurable maximum 8192 |
| `require_vertex` | `true`; a missing federation contract blocks the production plan |
| Vertex | Keyless AWS role → Google federation → dedicated service account; Sydney regional endpoint |
| Streaming | Enabled on the IAM-only Lambda URL and supported managed inference path |
| `model_aliases` | Optional explicit compatible chat-model pairs; alias routes prefer Vertex |
| `enable_model_fallback` | `false` until provider parity/denial testing; triggers only 429, 503, 504 or pre-stream connectivity/timeouts |
| `enable_domain` | `false` until certificate, WAF and runtime checks pass; no DNS mutation in the runtime stack |
| `dns/enable_cutover` | `false`; when approved, imports the captured existing record before updating it |
| PrivateLink | Explicit per-VPC opt-in; hourly endpoint costs apply |
| Logs | 14-day Lambda diagnostics; no application prompt, response, token or rendered configuration logging |
| Monitoring | CloudWatch dashboard and Lambda error alarms; existing approved SNS alarm topics are optional |
| Ownership | Service, repository, owner, environment, shared-consumer scope, cost centre, restricted data classification and tier-1 criticality tags; equivalent GCP labels where supported |
| Shared infrastructure | Existing Mumbai WAF SSM contract is consumed automatically; `product=shared` and `Name` tags follow current production resources |

The initial supported public model contract is **OpenAI Chat Completions** at
`POST /v1/chat/completions`, with explicit model IDs/aliases and `max_tokens`.
The policy engine denies other actions. Vertex forwards to its regional
OpenAI-compatible endpoint, signs with renewable AWS session credentials, caps
requests at 1 MiB and 64 messages, and does not forward caller credentials.
The URL origin is `AWS_IAM`, accessible to the gateway role rather than browser
credentials. Model requests are not automatically retried by the adapter.
The SDK credential supplier is tested for signed regional STS requests and
renewable session credentials; real Google token exchange is a separate release
check. Streaming/tool/structured-output parity and policy paths require live
synthetic acceptance before enabling failover. Embedding fallback is excluded.
Each alias has an explicit stable numeric priority so adding another alias does
not renumber live rules. Provider-specific request formats and old provider-prefix
URLs are not silently claimed compatible with this initial contract.

Native rate limits are documented by AWS as **fail-open** on service failure or
unresolved dimensions. They are not a strict financial cap. AWS reserved
concurrency bounds the Vertex adapter at ten invocations; this is not reserved
production capacity within a mixed caller pool. Measure concurrency/fairness,
provider quotas and billing before claiming a production reservation. Failover
may incur a second billable inference after an unknown upstream outcome and
never replays a tool's side effects. Credential failures do not trigger fallback.

## Identity and VPC integration

Provision one machine client per product/environment in the identity owner and
put its non-secret ID in `clients`. Map the AWS account explicitly: development
`737498657979`, platform `916521377677`, production `838547582458`. Runtime
tokens/secrets remain in the approved secret owner; never add them to tfvars,
SSM metadata, Lambda environments, logs or Terraform state.

Existing Mumbai VPCs and GCP workloads can use the authenticated HTTPS endpoint
through their existing egress. No broad peering, Transit Gateway, VPN or shared
CIDR trust is needed. Each application must consume the published contract and
obtain its own token. Cross-account consumers do not receive Terraform state or
database access. Provider scopes and machine credentials are separate from
network reachability. Their live onboarding is not established by this source.

For an approved **Sydney VPC**, instantiate `modules/agentgateway-consumer` using
that account's provider, two subnets, named caller security groups and the exact
gateway ARN. The module refuses account or region mismatches and limits ingress
to TLS from those groups. Native private DNS is for the AWS gateway hostname;
it does not turn the public CloudFront domain into a private endpoint. Existing
Mumbai VPCs are deliberately not silently converted into cross-region PrivateLink.
Development/platform Sydney resources would need their own separately reviewed
SCP permissions; this exception opens only four production roles.

The GCP binding trusts only the production Vertex Lambda role. No user or
development role may impersonate it. Service-account keys are not generated.
The custom GCP role permits only `aiplatform.endpoints.predict`; model allowlists
and the fixed regional endpoint are enforced in the gateway/adapter. IAM
resources that do not support GCP labels carry ownership in their descriptions.

## Reproducible local checks

```sh
cd shared/agentgateway/runtime
npm ci
npm test
npm run build
```

For `org`, `shared/agentgateway`, `shared/agentgateway/bootstrap`,
`shared/agentgateway/gcp`, `shared/agentgateway/dns` and
`modules/agentgateway-consumer`, run:

```sh
terraform init -backend=false -input=false -lockfile=readonly
terraform fmt -check -recursive
terraform validate
terraform test
```

All Terraform tests use mocks and do not apply cloud changes. CI runs these
checks with Node 24, locked dependencies/providers and read-only repository
permissions; it has no automatic production apply job.

## Existing production operator path

Shared production foundation stacks use management credentials for the existing
state bucket and assume `OrganizationAccountAccessRole` in production. The
gateway follows that path, then assumes its narrower Sydney gateway role.
STS is pinned to Mumbai so assuming the scoped role does not itself require an
organization-wide Sydney exception. Product SST deployments remain separate;
they use their existing environment-bound GitHub OIDC roles.

```sh
aws login --profile tesserix-mgmt --region ap-south-1
aws sts get-caller-identity --profile tesserix-mgmt --query Account --output text
python3 scripts/agentgateway_operator.py --stack bootstrap --profile tesserix-mgmt -- init -backend-config=bucket=tesserix-tfstate-329930151578
python3 scripts/agentgateway_operator.py --stack bootstrap --profile tesserix-mgmt -- plan -out=bootstrap.plan
```

Expected source account is `329930151578`. The existing production member role
is the default trusted deployment principal, so a new human identity is not
needed. Each stack keeps its own state key and checks the state bucket's owner.
Do not use the configured `tesserix-production` ReadOnly profile as a substitute.
The `tesserix-mgmt` login profile is not currently configured on this machine;
the operations SSO profiles currently fail authorization.

The same helper supports `--stack gateway`, `gcp` and `dns`. For GCP it obtains
a short-lived token from the existing `unidevidp@gmail.com` operator and passes
it only in the Terraform child environment, without changing global gcloud/ADC
configuration or writing token files. DNS uses an already supplied Cloudflare
token or the existing retained `prod-cloudflare-api-token` source, as the current
foundation helper does. Stale ambient AWS credentials/debug logging are removed
from the child environment so the selected profile controls authentication.

Use `--auth-mode member` only with an already assumed production foundation role,
and `--auth-mode direct` only for the already assumed scoped gateway/OIDC role.
Bootstrap accepts only foundation/member. Direct CI additionally needs explicit
access to management-owned state; this change does not broaden its bucket policy.
GitHub trust uses the verified immutable repository subject
`repo:tesserix@263674381/aws-foundation@1487723365:environment:production`.
No protected production environment currently exists on this repository, so
OIDC deployment stays disabled until that existing production control is set up.

## Deployment sequence and approval boundaries

1. Run `python3 scripts/agentgateway-preflight.py --profile tesserix-mgmt`. It prints
   sanitized read-only status and exits nonzero unless the dedicated AWS deploy
   role, Sydney discovery, GCP project and federation discovery are accessible.
   It uses the same member/gateway role chain and explicit GCP operator. Before
   bootstrap creates the scoped role it is expected to report not ready.
   It is a readiness check, not proof of every write permission or approval.
2. Establish approved bootstrap credentials and existing state-bucket access.
   Initialize each stack against the foundation bucket, using its separate
   checked-in state key. `bootstrap/` trusts the existing production member role
   by default. The state owner must permit any new direct CI role; S3 IAM permissions
   alone do not bypass a cross-account bucket policy or KMS key policy.
3. Capture the current organization policy/attachments before an approved policy
   mutation. Review `org/` with `enable_agentgateway_sydney=true`. This creates
   and attaches a second restrictive SCP before moving `RegionFloor` out of the
   old policy. Source compact policy currently exceeds 5,120 characters, so the
   enabled form splits it; both resulting policies are size-tested. Check root
   attachment quotas and live policy drift before apply. Default false preserves
   existing semantics. Review organization-wide plan contents, not only this flag.
4. Review/apply `bootstrap/` using the named production-IAM approval. Review/apply
   `gcp/` using a GCP principal authorized for the named project/IAM changes.
   Copy its non-secret output into the root `vertex` contract and choose approved
   Sydney models/regions. Confirm exact Bedrock Mantle model/profile IAM resources;
   catalogue presence alone does not establish entitlement or inference locality.
5. In `dns/`, keep `enable_cutover=false` and review the certificate/validation
   plan. No existing production hostname is changed. Supply the retained platform
   Cloudflare credential externally and keep the exception's existing ownership.
   The verified production account currently has a `mark8ly.com` certificate only,
   so a new certificate for this hostname is necessary. Its lifecycle is retained.
6. Review/apply the root stack with real client IDs, approved model resources and
   the GCP contract. Test first through its AWS/CloudFront hostname. Metadata is
   published under `/platform/agentgateway/production/*` in Sydney. It contains no
   credentials. Activate `org/activate_agentgateway_cost_tags=true` through the
   management billing owner once the tags appear; tags alone are not billing
   activation. Model spend may need tagged inference profiles/provider billing
   reconciliation, independently of gateway hosting tags.
7. Exercise synthetic positive/negative JWT/client cases, output bounds, quota
   attribution, policy availability failures, PII/injection checks in both
   directions, Bedrock invocation, Vertex token renewal beyond expiry, streaming
   cancellation and configuration restart/readback. Confirm at least one
   permitted local inference path; reject global/cross-region profiles unless
   separately approved. Verify any alias/fallback with compatible models and
   unknown outcomes before enabling its flag.
8. Review `enable_domain=true` with the validated certificate ARN and the existing
   production CloudFront WAF contract in Mumbai. Its current verified ARN is
   recorded in the evidence; `web_acl_arn=null` discovers it. The existing ACL's enforcement/count configuration must be
   checked; attaching it is not proof that its rules block. Origin JWT and policy
   checks still apply on the direct managed endpoint; CloudFront WAF alone is
   not an origin-only enforcement boundary.
9. Capture the exact current Cloudflare DNS record and content, the old routing
   configuration, and recoverable old PostgreSQL/virtual-key/session history.
   With named approval for replacing **agentgateway.tesserix.app**, set
   `dns/enable_cutover=true`, pass the existing record ID and verified CloudFront
   hostname, inspect the import/update plan, then apply. Cloudflare remains DNS
   owner; proxying is off to avoid a second CDN's streaming timeouts. DNS cutover
   does not migrate old console data or clients automatically.
10. Update and verify each product/environment's client integration. Preserve old
    databases, configuration and identities through an agreed retention/recovery
    window. Reconciliation, live database migration, rollback, deletion and old
    GKE retirement remain separately named actions. Do not point DNS back after
    new state writes without reconciling policy/key changes.

No `terraform apply` is authorized merely by merging this source. A production
plan must be concrete and reviewed, with active account/project/region and exact
targets stated. A source merge is not evidence that credentials, GCP bindings,
provider models, DNS, persistence migration or any application's onboarding work.

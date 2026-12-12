# Agentgateway on AWS: feasibility, migration and cost study

## Implementation decision and review boundary

The owner selected **Sydney and a narrowly scoped SCP exception for review** on 12 December 2026. Implement one foundation-owned production AgentCore Gateway in AWS account `838547582458`, region `ap-southeast-2`, with a keyless Vertex adapter targeting `australia-southeast1`. Development, platform and production use separately provisioned machine clients. The Fargate figures below are comparison scenarios, not the selected deployment.

Additional read-only discovery established that the existing organization policy explicitly denies AgentCore and EC2 discovery in Sydney. AWS's native AgentCore guardrail-policy documentation lists Sydney as supported and Mumbai as unsupported for Bedrock checks. The Mumbai Bedrock `ListGuardrails` API works; that does **not** establish that AgentCore's separate native `InvokeGuardrailChecks` integration works there.

Provider inspection found that AWS Terraform provider 6.75.0 supports inference targets but its Policy resource only supports `definition.cedar`. Native guardrail policies require `definition.policy`, and newer model/rate-limit operations also need coverage. A small, Terraform-owned CloudFormation custom resource can bridge unsupported operations with explicit create/read/update/delete ownership and retries, rather than pretending ordinary Cedar syntax enforces guardrails. Its removal requires a future state handoff when native provider support arrives.

Authorization observed: production AWS SSO ReadOnly succeeds; production/management operations profiles fail; GCP account `admtesserix@gmail.com` cannot list workload identity pools. Source integration and mocked plans can be completed, but authenticated write plans and runtime acceptance remain blocked until scoped deployment identities are usable. Do not call this system deployed or fully verified from local tests.

Review authorization covers source changes and a proposed scoped SCP exception. It does not authorize applying an organization policy change, production rollout, database migration, DNS replacement or deletion. The final saved production plans and named actions require their explicit approval. No shared GKE state or secrets are to be deleted by the new stacks.

Study date: 12 December 2026. Research and read-only discovery; no infrastructure, DNS, database or repository changes performed. Amounts are USD before tax, at 730 hours/month. No inference requests were made.

## Managed-first update following the user's cost question

The Fargate recommendation below applies if retaining Solo/agentgateway is required. After examining current managed services, the preferred next evaluation is **managed-first**, with Fargate retained as the compatibility fallback. Direct Vertex/Bedrock calls remove the standalone gateway compute bill; they do not replace shared gateway governance by themselves.

Current AWS documentation explicitly describes AgentCore Gateway inference targets, model routing, multi-provider governance through Bedrock Guardrails/AgentCore Policy, model fallback, and custom domains through CloudFront. This is a stronger alternative than treating AgentCore as MCP-only. Built-in inference connectors currently listed are `bedrock-mantle`, `bedrock-runtime`, `openai`, and `anthropic`; Vertex is not listed. Custom provider targets exist, but Vertex authentication/renewal and wire-format compatibility still need proof. Do not represent it as a verified drop-in Vertex replacement. Custom-domain guidance supports keeping `agentgateway.tesserix.app` through CloudFront/ACM; no ALB is inherently required in that option, and Cloudflare can continue to host DNS. Existing Solo console, virtual-key database/history and Registry ownership are separate migration concerns.

AgentCore published Gateway API invocation pricing is $0.005/1,000 operations (examples include ListTools, InvokeTool and Ping), with no minimum commitment. Search/indexing, policy, guardrails, observability, transfer and model inference are separate. Confirm the applicable inference-routing meter and selected-region availability before using the tool-operation figure as an LLM-route quote.

Google Model Armor is a managed prompt/response security service usable with Google and other clouds, covering prompt injection, harmful content and sensitive-data protection. It is not itself a complete gateway, dashboard or cross-provider router. Its published standalone PAYG pricing is 2M tokens/month free, then $0.10 per additional 1M screened tokens; 100M screened tokens would be $9.80 before applicable extra services. Vertex's built-in model safety controls are also distinct from an organization-wide routing/authorization service. Google API Gateway and Apigee are separate products and must not be assumed equivalent to a Vertex model endpoint.

Bedrock Guardrails published rates include content filtering at $0.15/1,000 text units and sensitive-information filtering at $0.10/1,000 text units; a text unit is up to 1,000 characters, rounded per assessed input. At 100k exchanges with one input unit and two output units, those two filters together cost $75. This is an illustrative selected-filter workload, not equivalent to every Model Armor feature or the full application bill. Other APIs/filter choices have different rates; validate the intended path and region.

Next decision gate: compare (1) AgentCore Gateway + Bedrock Guardrails, proving the Vertex target, (2) existing application backend calling Vertex/Bedrock with managed safeguards and a small serverless entrypoint only if the shared domain is needed, and (3) standalone agentgateway on Fargate. Measure the complete request path, persistence/console parity, environment budgets, streaming and authentication before choosing. Managed request charges can be far below $90–130/month hosting at low volume, but guardrail/model/edge/logging charges and any adapter runtime must be added.

Additional sources checked:

- https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway.html
- https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-targets-inference.html
- https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-inference-connector.html
- https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-inference-provider.html
- https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-custom-domains.html
- https://aws.amazon.com/bedrock/agentcore/pricing/
- https://aws.amazon.com/bedrock/pricing/
- https://docs.cloud.google.com/model-armor/overview
- https://cloud.google.com/security/products/model-armor#pricing

## Recommendation

Run the upstream agentgateway standalone runtime as an ECS service on Fargate. Start with two on-demand tasks across two availability zones, an HTTPS Application Load Balancer, PostgreSQL-backed configuration/logging, and a shared Valkey-backed rate limiter. Keep `https://agentgateway.tesserix.app/` as the browser and machine hostname. Preserve separate UI and API listener policies. Separate console tasks are an optional small additional cost if independent UI/API availability is required.

ECS is the orchestrator; Fargate and EC2 are alternative compute choices under ECS. ECS itself does not introduce an EKS-style cluster control-plane charge. Fargate is the preferred initial choice because the gateway is small and I/O-heavy and does not need host administration. Validate ARM64 image support and load before choosing ARM. The estimate below includes an x86 fallback.

This removes the Kubernetes requirement for the gateway runtime. It does not automatically remove dependencies on GKE-hosted Zitadel, OpenBao, Registry, MCP backends, token optimizer, or application runtimes. A complete GKE exit needs separate ownership and migration for each retained dependency.

## Evidence and current state

### Checked-in configuration, not live GKE acceptance

The owning repository is `tesserix/tesserix-k8s`, locally at `../tesserix-k8s`.

- `charts/apps/agentgateway-console/values.yaml`: upstream `cr.agentgateway.dev/agentgateway:v1.4.1`, two replicas, standalone mode without `XDS_ADDRESS`.
- `charts/apps/agentgateway-console/files/config.yaml`: PostgreSQL databases `agentgateway_config` and `agentgateway_logs`, `storage.mode: hybrid`, OIDC console, strict JWT/role protection, virtual keys, Vertex ADC, and provider routes. Sensitive startup-config logging is explicitly suppressed elsewhere in the chart; preserve this mitigation.
- `charts/apps/devai-ai-gateway/values.yaml`: two production model-gateway replicas, controller/xDS configuration, Registry ownership, GCP Workload Identity, 15-minute route timeout, and shared remote rate limits.
- `docs/agentgateway-console.md` and `docs/agentgateway-public-oauth.md`: public provider prefixes currently terminate on the xDS model gateway; browser fallback terminates on the standalone console. Moving only the console does not move production model traffic.
- Registry owns generated production routes/policies/backends. Current consumers use cluster DNS, Istio workload identities and network policies. These cannot be copied unchanged to ECS.
- Vertex is configured with region `global`. No Bedrock provider appears in the inspected console/provider baseline. This is not evidence of absence in inaccessible live overlays.
- Current baseline includes Anthropic, OpenAI, Gemini, Vertex, Groq, OpenRouter and an in-cluster Nemoclaw backend. Preserve retained contracts; do not silently drop routes when adding Bedrock.

### Live observations

- GCP configuration: account `admtesserix@gmail.com`, project `tesseracthub-480811`, region `asia-south1`; Kubernetes context `gke_tesseracthub-480811_asia-south1_tesseract-prod-in-gke`, target namespace `agentgateway-system`.
- Live GKE inspection timed out, including outside the network sandbox. Running replicas, database contents and live configuration could not be verified.
- Public gateway returned HTTP 530 through Cloudflare. A subsequent check outside the network sandbox returned `error code: 1033`, consistent with a Cloudflare Tunnel connection problem. This establishes an observed access failure, not its full root cause.
- Default AWS credentials were invalid and the production-ops profile lacked access. The production ReadOnly profile succeeded: account `838547582458`, role `AWSReservedSSO_ReadOnly_8dc56911406407ca`, region `ap-south-1`.
- Production ECS has a Mark8ly cluster. Prefer a foundation-owned gateway service/cluster so a product teardown cannot remove shared gateway resources. A separate ECS cluster has no separate cluster charge.
- Production RDS: `prod-postgres`, PostgreSQL 17.9, `db.t4g.small`, private, single-AZ, 20 GiB gp3, 14-day backup retention, available. Reuse is conditional on capacity, storage growth and operational ownership; those were not measured.
- Production VPC `vpc-025f1580efc00ec41` has a running `t4g.nano` instance named `prod-nat`. Its routes, failover and throughput were not validated.
- No ALBs and no ElastiCache replication groups were returned in this account/region. This does not rule out every cache or load-balancing technology.
- Bedrock's Mumbai Anthropic catalog returned active streaming models including `anthropic.claude-haiku-4-5-20251001-v1:0` and `anthropic.claude-sonnet-4-6`, with `INFERENCE_PROFILE` support. Catalog presence does not establish account access, usable quotas, approved processing regions or successful invocation.

## Proposed traffic and state boundaries

```mermaid
flowchart TD
    Clients[Development, platform and production callers] --> Edge[Cloudflare DNS / optional proxy and WAF]
    Operators[Operators] --> Edge
    Edge --> ALB[ACM HTTPS ALB: agentgateway.tesserix.app]
    ALB --> API[ECS Fargate gateway API: two AZs]
    ALB --> UI[OIDC console listener or separate service]
    API --> PG[(Private PostgreSQL: config and usage databases)]
    UI --> PG
    API --> Limits[Remote rate-limit service]
    Limits --> VK[(Valkey primary and replica)]
    API --> BR[Bedrock: scoped ECS task role]
    API --> WIF[GCP federated short-lived identity]
    WIF --> Vertex[Vertex: approved model and region]
    API --> Telemetry[Bounded logs and metrics]
    UI --> IDP[Zitadel]
    Owner[Registry policy owner / validated config delivery] --> API
```

ALB routes existing provider prefixes to the authenticated API listener and browser/UI paths to the OIDC listener. Preserve exact callbacks `/oauth/callback` and any retained legacy `/oauth2/callback`. Keep raw admin/config-dump, readiness, xDS and database ports private. Authorize native console APIs as carefully as browser pages. Reserve paths explicitly so a generic `/api/*` rule does not expose administrative endpoints or swallow machine traffic.

Use ACM certificates, origin TLS and an ALB hostname as the Cloudflare DNS target; Route 53 is not required just to keep the domain. Cloudflare proxying is optional. Validate its plan-specific response/idle limits for time-to-first-token, SSE and long operations. An ALB does not remove a Cloudflare timeout while the proxy remains enabled. DNS-only plus AWS WAF is an alternative with additional WAF charges. Do not cache authenticated API responses. If proxying, restrict origin access and validate origin requests; do not assume a public ALB hostname is secret.

Private task subnets are preferred. Reusing the existing NAT lowers incremental cost but retains its failure domain. Gateway access to Vertex needs working outbound HTTPS. Dedicated resilient egress is an explicit priced option, not an assumed free feature. Bedrock VPC endpoints are optional; calculate per-AZ hourly and processing charges before adding them.

## Persistence and ownership

- PostgreSQL holds console-managed overlays, virtual keys and supported runtime records; Git/config artifacts hold the baseline. No SQLite or local task disk as authoritative storage, and no EFS solely to persist gateway settings.
- Preserve both existing databases and their owners/permissions, virtual-key records, retained usage history and required session encryption material. Registry has separate authoritative state and must also be accounted for if it moves.
- Start migration on the current gateway version against an isolated restored copy. Rehearse any upgrade separately: upstream 1.8.1 documentation describes behavior changes since checked-in 1.4.1. Do not run two versions against production storage before schema compatibility is established. Startup may apply schema changes.
- Upstream hybrid storage does not let DB resources overwrite file-owned resources of the same name. Keep one owner per resource: Registry-owned routes must not compete with operator UI or file-owned routes. The current Kubernetes reconciler needs a supported standalone resource/config output before xDS production gateways can be retired. Prefer its existing supported API; add an adapter only if none exists.
- Test cross-replica configuration propagation, virtual-key revocation and session behavior. A shared database alone is not proof that every change reaches every replica immediately.
- Use TLS to the private DB, least-privilege database roles and bounded connection pools. Avoid exhausting the existing small shared instance with multiple task pools.
- Keep request metadata and usage accounting; leave full prompt/completion capture disabled by default. Current upstream docs say content capture is opt-in. Proposed retention: 30 days detailed metadata and a separately agreed aggregate billing retention; confirm requirements before enforcing deletion.
- Retain encrypted backups/PITR and independently accessible restore material. Rehearse an isolated restore and re-opened UI/key/config checks. Proposed recovery targets to validate: config RPO at most 5 minutes and RTO at most 60 minutes. Async request logging is not an exact financial ledger; reconcile provider billing and measure crash-related log loss.
- RDS backups protect data; single-AZ RDS does not provide AZ failover. Multi-AZ is recommended when all environments depend on this production service.
- Secrets: follow the platform's OpenBao-first policy and its independently recoverable bootstrap contract. Confirm an AWS-accessible highly available secret path. Leaving the only usable secret service on GKE prevents a complete GKE exit. AWS Secrets Manager is an architectural alternative requiring an explicit policy decision, not an automatic replacement.

## Vertex and Bedrock integration

### Vertex

Use GCP Workload Identity Federation scoped to the exact AWS task role/account and a dedicated GCP service account with only required Vertex permissions. Retire GKE KSA bindings only after cutover, in a separately approved action.

This needs a real Fargate proof. Agentgateway documents ADC; that does not establish support for every external-account credential type in the pinned binary. Google's AWS federation guide discusses EC2 metadata and AWS environment credentials; ECS supplies task-role credentials at a container endpoint. Prove automatic renewal from that endpoint through the selected auth library. If native support is missing, evaluate a narrowly scoped credential helper/broker and its supported token interface. A one-time exported token or copied long-lived GCP JSON key is not the target solution. Test renewal beyond token expiry and task replacement.

Do not inherit `global` blindly for sensitive data. Select model, capability, region and processor terms explicitly. For Common Ground, AU-region eligibility is a release condition; Mumbai infrastructure does not satisfy an AU processing requirement. Sydney gateway hosting also does not by itself prove AU-only provider processing.

### Bedrock

Use the ECS task role, distinct from the execution role, and the AWS credential chain; upstream explicitly documents ECS container credentials. Grant `bedrock:InvokeModel` and `bedrock:InvokeModelWithResponseStream` only for approved models/profiles and required destination resources. Verify exact endpoint/IAM behavior against the selected gateway version. Avoid static AWS access keys. Keep account model access, quotas and profile routing as separate checks.

Mumbai's inspected Anthropic catalog entries require inference profiles. Inspect each profile's destination regions, resource policies and data terms before approving it. Do not equate the API endpoint region with the processing region. Test direct requests, streaming, structured outputs, tools, cancellation and usage attribution using synthetic data in an authorized verification phase.

### Routing and failover

Expose stable capability aliases such as `chat-fast`, `chat-quality` and separate embedding aliases. Map aliases to pinned approved models; avoid unrestricted production wildcard model selection. Vertex can be primary and Bedrock secondary only for capabilities both satisfy.

Fail over on explicitly classified availability/quota failures within a bounded total retry budget. Do not fail over authentication errors, invalid inputs, policy denials or safety refusals. Once streaming starts, do not restart on another provider and append incompatible output. A timeout can still mean billable upstream work; cancellation is best-effort. Never replay tool effects automatically. Embedding dimensions and vector spaces must remain compatible with the index; a new embedding model generally needs versioning/reindexing, not transparent fallback.

## One production gateway for all environments

One service/domain is reasonable; one shared credential and unbounded shared quota are not.

- Separate machine clients, virtual keys and provider roles/projects where needed for each product and environment. Derive environment/product/tenant authority from verified identities and provisioned metadata; a caller-supplied header is not authorization.
- Enforce request, token, spend and concurrency ceilings per product/environment, plus aggregate provider ceilings. Reserve production concurrency and stop development traffic first under pressure.
- Use shared remote limits. The current local 600-RPM limiter is per instance and changes aggregate behavior when tasks scale. Shared counters and atomic reservations are needed for strict aggregate budgets; delayed telemetry is not a hard spend cap.
- Persist audit attribution with request ID, authenticated subject, environment, product, selected provider/model, status, token usage and cost basis. Avoid raw personal identifiers and high-cardinality metrics. Reconcile against provider billing; catalog pricing estimates may differ from cached-token, batch or contracted rates.
- Deploy configuration progressively with validation and immutable versions. A shared gateway creates a shared release and outage boundary even when credentials are isolated.

## Monthly hosting estimate

Published regional AWS price lists were fetched during this study. Fargate/ALB/ElastiCache lists were published 10 December 2026; RDS list 11 December 2026. These are on-demand public rates, not a measured bill or negotiated quote.

Low-volume Mumbai baseline assumptions: two API tasks, each 0.5 vCPU/1 GiB; two rate-limit service tasks, each 0.25 vCPU/0.5 GiB; Valkey primary/replica; one ALB; average one consumed LCU; minimum two public ALB IPv4 addresses; existing PostgreSQL and NAT have sufficient capacity. Console shares runtime initially; independent console tasks are an increment. Load and memory requirements are unmeasured.

| Item | Monthly USD | Basis |
|---|---:|---|
| Two ARM gateway tasks | 21.21 | 730 × 2 × (0.5 × 0.02383 + 1 × 0.00261) |
| Two small ARM rate-limit service tasks | 10.60 | 730 × 2 × (0.25 × 0.02383 + 0.5 × 0.00261) |
| ALB base | 17.45 | 730 × 0.0239 |
| ALB capacity allowance | 5.84 | 730 × 0.008 × 1 average LCU |
| ALB public IPv4 minimum | 7.30 | 730 × 2 × 0.005 |
| Two Valkey cache.t4g.micro nodes | 23.36 | 730 × 2 × 0.016 |
| Logs, metrics, config storage, backup increment | 5–15 | Planning allowance; retention and volume dependent |
| Reused RDS/NAT | No new fixed capacity assumed | Existing costs continue; additional usage is not free |
| Baseline incremental sum | 91–101 | Before contingencies, independent UI and model/network usage |

Use **$90–130/month** as the ARM planning band. Equivalent x86 task compute adds about **$25/month** for this gateway plus limiter sizing; budget **$115–155/month** if ARM is unsuitable. Separate two console tasks at 0.25 vCPU/1 GiB ARM add approximately **$12.51/month**, before extra telemetry and load. An AWS WAF or paid Cloudflare plan is not included.

| Deployment option | Planning band USD/month | Qualification |
|---|---:|---|
| Lean Fargate, reuse database and NAT | 90–130 | Additional spend; existing single-AZ DB/NAT limitations remain |
| Fargate + dedicated small Multi-AZ RDS | 170–230 | Adds DB/storage/headroom; still reuses existing egress |
| Fargate + dedicated Multi-AZ RDS + resilient dedicated egress | 250–380 | Rough allowance; exact NAT/endpoint topology and traffic require pricing |
| ECS on EC2 | Quote after workload sizing | Can be economical with spare hosts or steady larger load; needs two-AZ hosts, patching, AMIs, capacity and draining; not chosen for this small gateway |
| Single EC2/Lightsail-style host | Potentially cheaper | Single failure/maintenance boundary; unsuitable as the preferred shared production design |
| New EKS | Higher fixed overhead | Standard-support control plane alone is commonly $73/month at $0.10/hour, before workers and the same storage/network components |

Dedicated Mumbai RDS PostgreSQL db.t4g.small Multi-AZ public compute rate is $0.084/hour, or $61.32/month, before storage, I/O, backups beyond allowances and burst credits. Existing single-AZ small compute is $30.66/month; this existing spend is not a new migration charge. Shared RDS upgrade economics differ from adding a separate database instance.

For Sydney, the same ARM task sizing costs $51.86/month for gateway plus rate-limit tasks, versus $31.81 in Mumbai. Sydney ALB base is $18.40 versus $17.45; together that is roughly $21 more before regional differences in database, cache and transfer. Fetch a complete Sydney quote if AU locality determines placement.

Costs excluded from these bands: Vertex/Bedrock inference, model guardrail calls, internet/cross-cloud and inter-AZ transfer, traffic-dependent NAT/LCUs, paid Solo support/licensing, paid Cloudflare, Registry/auth/secrets migration, dedicated monitoring infrastructure, taxes and engineering time. No evidence of a paid enterprise license requirement was found in inspected upstream image configuration; confirm contractual subscriptions separately.

Model usage can dominate hosting. Calculate monthly inference as input tokens/1M × model input price + output tokens/1M × output price, separately accounting for cache writes/reads, other modalities, guardrails and retries. For illustration only, 100k requests at 2k input and 500 output tokens equals 200M input and 50M output tokens. At hypothetical $0.30/$2.50 per million this is $185; at hypothetical $3/$15 it is $1,350. Those are sensitivity assumptions, not quoted Vertex/Bedrock prices. Select exact models/regions before giving a model bill.

Migration savings equal genuinely avoidable old costs minus new costs. Moving gateway pods off a shared GKE cluster saves little if nodes do not scale down and shared databases, mesh and control plane remain. No current GKE bill or gateway usage sample was available, so a savings percentage would be unsupported.

## Delivery sequence and production acceptance

1. Recover read-only GKE access and inspect live routes, versions, usage, config overlays, virtual-key/session storage and dependency owners. Capture 7–30 days of concurrency, token usage, memory, CPU, logs and traffic. Resolve the observed Cloudflare 1033 issue independently.
2. Confirm foundation ownership/account and region. Mumbai matches existing production infrastructure; select Sydney for workloads whose processing requirements demand it. Decide availability target, data retention, RPO/RTO, secret access and whether the registry/auth dependencies also move.
3. In `aws-foundation`, prepare Terraform/task definitions, network rules, ALB/ACM, task roles, DB/cache policy, monitoring and cost labels. Keep owning runtime/config code in its repository. No new production resources are created merely by this study.
4. Prove standalone route parity and Registry integration with a nonpublic disposable test task, synthetic requests and isolated restored PostgreSQL. Use the production account for the candidate if desired; this is not a second permanent development gateway.
5. Prove Vertex federation renewal and Bedrock task-role invocation, approved regions/profiles, streaming, tools, structured output and denial paths. Measure all retries and cancellation. Verify the existing version first; evaluate the upstream upgrade separately.
6. Rehearse backup/restore, credential delivery, two-task restarts, cross-replica changes/revocation, DB outage, rate-limit failure, provider outage, rolling drain and long-lived streams. Fargate's bounded stop timeout and ALB drain behavior must be tested against existing 15-minute operations; do not promise lossless arbitrary-length streams through task replacement.
7. Before the named production migration, back up/capture recoverable configuration and DB state, pause the authoritative UI/Registry writers for a bounded final sync, restore and reconcile counts/permissions, then establish the new single writer. Avoid uncontrolled bidirectional writes.
8. After explicit production rollout/database-migration approval, cut over ALB routing and the Cloudflare domain with a bounded observation window. Preserve existing routes/callbacks. Update internal clients from cluster-local URLs to the authenticated shared endpoint and validate each consumer after reopening.
9. Retain the old route/config artifacts for the agreed recovery window. A recovery plan must address config writes since cutover, token revocations and schema changes; simply pointing DNS back can lose state. Production rollback needs its named approval. Remove old Kubernetes resources, bindings, tunnels and retained data only after separate named retirement/deletion approval.

Proposed acceptance: no unauthenticated model/admin access; environment quotas and identity isolation work across replicas; provider refresh survives expiry/restart; no prompt/credential content in logs; retained configuration/keys/history reopen after task replacement and tested restore; streaming/cancellation/draining behavior is measured; all retained provider/MCP routes have explicit parity or excluded scope; approved region constraints hold; telemetry cost fits the chosen allowance. Two tasks alone do not prove a 99.9% service SLO when storage, NAT, identity and secrets remain single points.

## Sources and commands

Local sources: `../tesserix-k8s/docs/agentgateway-console.md`, `docs/agentgateway-public-oauth.md`, `docs/agentgateway-registry-ownership-capture.md`, console/provider chart values and config, controller Argo Application; `../aws-foundation/shared/prod/README.md` and `shared/platform/README.md`; Common Ground product/business/architecture references. Repository documentation is evidence of intent/source, not live acceptance.

Official upstream sources:

- https://agentgateway.dev/docs/standalone/latest/
- https://agentgateway.dev/docs/standalone/latest/documentation/setup/storage/
- https://agentgateway.dev/docs/standalone/latest/documentation/setup/database/
- https://agentgateway.dev/docs/standalone/latest/documentation/observability/access-logs/database/
- https://agentgateway.dev/docs/standalone/latest/integrations/llm/providers/vertex/
- https://agentgateway.dev/docs/standalone/latest/integrations/llm/providers/bedrock/
- https://agentgateway.dev/docs/standalone/latest/documentation/configuration/security/backend-authn/providers/aws/
- https://agentgateway.dev/blog/2026-12-01-agentgateway-v1.8.1/
- https://docs.cloud.google.com/iam/docs/workload-identity-federation-with-other-clouds
- https://aws.amazon.com/vpc/pricing/
- https://aws.amazon.com/fargate/pricing/
- https://aws.amazon.com/eks/pricing/
- https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonECS/current/ap-south-1/index.json
- https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSELB/current/ap-south-1/index.json
- https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonElastiCache/current/ap-south-1/index.json
- https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/ap-south-1/index.json

Executed read-only checks included `git status --short`, `graft ask ... --source`, scoped `rg`/file reads, `gcloud config list`, `kubectl config current-context`, `kubectl ... -n agentgateway-system get deployments,statefulsets,pvc,services -o wide` (timed out), public `curl` checks, `aws sts get-caller-identity` for default/ops/read-only profiles, and with `--profile tesserix-production --region ap-south-1`: `aws ecs list-clusters`, `aws rds describe-db-instances`, `aws elbv2 describe-load-balancers`, `aws ec2 describe-instances`, `aws elasticache describe-replication-groups`, and `aws bedrock list-foundation-models --by-provider Anthropic`. Published JSON rates were parsed locally. No deployment, migration, deletion, provider invocation, commit or push was performed.

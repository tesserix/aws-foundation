# Central platform gateway

One logical gateway serves all products at `https://agentgateway.tesserix.app/`.
The [Solo.io ECS stack](solo/) belongs only to AWS platform account
`916521377677` in Mumbai. Two ARM64 Fargate tasks provide redundancy behind
one ALB. Neither product production nor devtest owns a gateway. Nightly product
shutdown must never stop the shared service.

The dedicated [Platform runtime](../agent-runtime/) stops both services at
23:00 Melbourne time and checks again at 23:30. Start both manually when needed.
See the [platform delivery runbook](../../docs/operations/agentgateway-workflow-delivery.md).
The [earlier AgentCore design](legacy-agentcore.md) is historical.
Do not apply the Terraform root in this directory, the old bootstrap or the
old Sydney DNS stack. The dispatch workflow allows only `solo/` and `gcp/`.

## Client contract

| Request | Result |
| --- | --- |
| GET / | Cognito Google sign-in opens the native Agentgateway UI. |
| /console/* | Native assets, authenticated management operations and interactive tests. |
| POST /v1/chat/completions | Authenticated JSON chat with a model alias, messages and an integer max_tokens of 1–4096. Optional temperature and stream. Only the `vertex-chat` alias also accepts response_format for an object JSON schema. |
| POST /v1/speech | Only roamie-api-production. Up to 1,000 characters and Sulafat or Algieba. Uses federated Vertex global Gemini 3.8 Flash TTS. No caller-selected model, URL or headers. |
| Other paths | Denied. Admin and metrics ports stay private. |

Use a different approved machine identity per product and environment.
The gateway verifies the Cognito issuer, access token type, scope and signature, allowlists client_id
and removes the bearer token. The task signs Bedrock calls with AWS credentials.
Vertex uses the platform task role and Google federation. No static provider keys.
The public hostname must never be wired to the gateway's local admin interface.
The adapter serves the upstream UI pinned to the same release
as Solo. Update the archive checksum and revision in Dockerfile.solo when
upgrading. The native home and /llm/playground use the existing Google session.
The /platform overview reads selected fields from fixed loopback APIs.
Counters show requests reaching each configured route on the responding task
since it started. They reset on replacement and are not billing totals.

The native LLM playground uses the ALB session at POST /console/chat. It requires
the gateway origin and a signed access token for the browser app, with a limit
of 1,024 output tokens per test. No machine credentials enter the browser.
The shared browser client has its own rate bucket. The private load balancer
probe remains /ready. Configuration, logs and debug APIs are not published.

* `bedrock-chat` uses an explicit on-demand foundation model in `ap-south-1`.
  General clients use single-region models only. Roamie camera failover has a narrow exception for two India-only profiles (Claude Haiku 4.5 and GPT-5.6 Terra). The Roamie API must require India v1 consent before using either schema. The gateway issues requests in Mumbai and processing can also occur in Hyderabad. No global profiles. Verify destination regions, support for structured image input, pricing, access and quotas before enabling this feature. Missing usage or rates mean unknown cost.
* `vertex-chat` uses the regional OpenAI-compatible Gemini endpoint in
  `asia-south1`. The local adapter forwards only provider authorization.
* Each replica allows 60 requests and 50,000 tokens per minute per client.
  These are independent token buckets. Load balancing, restarts and rolling
  deployments affect totals. They do not provide a hard global billing cap.
  Regional WAF also applies an approximate 300 requests/minute per source IP.
* This staged contract does not provide the old console, MCP, A2A, speech,
  automatic failover or the legacy AgentCore content guardrails. Require a
  separate content-safety and usage review before customer traffic.

### Operator checks and limits

The adapter verifies Cognito independently before paid forwarding. Each task
admits four simultaneous chats per machine client or verified browser subject
and 16 total. WAF applies a second approximate IP limit of 120 requests per
minute across the two chat paths. A shared NAT can hit this before individual
clients hit their quotas. Respect HTTP 429 and Retry-After when present.
The adapter accepts text turns with only role and content, a temperature
between 0 and 2, and rejects common private key and credential markers.
This check cannot detect every secret, prompt injection or unsafe response.

Chat and console API responses carry a server-generated X-Request-Id. Search
the gateway CloudWatch log group by requestId. Adapter events contain the
operation, verified client alias or hashed admin subject when available,
model alias and guard outcome when evaluated, status and duration. Keep
prompts, tokens and responses out of diagnostics. The five-minute alarms
trigger at 20 authentication or permission denials, 10 throttles or three
server errors observed by the adapter. Inspect the WAF metrics separately
for edge blocks. Alarms have no notification destinations. Check target
health separately because a stopped service emits no request events.

### Restricted model exercises

In a fresh playground chat, select one of the aliases below. Only verified
administrators and the Platform probe may use them. Use one user message,
no streaming and at most 1,024 output tokens. Start a new chat for each test.

* For `compliance-review` use fictional or redacted public policy excerpts
  up to 8,000 characters. Try “Policy requires quarterly access reviews.
  Evidence shows a January review only.” Qwen should cite evidence, identify
  gaps and refer decisions to a human. Check every claim against the source.
  The email and long-number filters cannot establish that data is anonymous.
* For `coparenting-eval` send exactly `schedule-change`. The gateway supplies
  a fixed fictional Friday pickup exercise to Ministral. No real family data
  is permitted on this Mumbai gateway. Production use requires Australian
  processing, consent and family authorization checks in the product.

## Offline verification

From `shared/agentgateway` with Docker, Node and Terraform installed, run

```sh
(cd runtime && npm ci && npm test && npm audit --omit=dev)
docker build -t roamie-solo-adapter:check -f runtime/Dockerfile.solo runtime
node --test solo/tests/gateway.test.mjs
for stack in solo gcp; do
  (cd "$stack" && terraform init -backend=false -lockfile=readonly && terraform validate && terraform test)
done
```

The real pinned gateway and adapter share localhost in the integration test.
Synthetic signing keys and provider stubs check authorization, isolated request
limits, model rewrites, regional SigV4 and Vertex forwarding. The test does not
check live entitlement or token exchange. At each release verify the latest
stable upstream tag and multi-architecture digest, then rerun these tests.


## Administrator access

Both approved Google identities have the same permissions. The ALB authenticates
the console paths. The adapter validates the browser client, Google username,
subject, scope and access token signature before proxying management requests.
Writes also require the exact console origin. Machine client tokens do not grant
admin access. Profile, shutdown, debug and file-replacement endpoints stay private.

The optional console_database setting switches the gateway from read-only to
hybrid storage. Use a separate database and restricted login on Platform Postgres,
with two connections per task and enough headroom for three tasks during rollout.
Inject the connection URL through the ECS execution role from the dedicated
platform/agentgateway-db secret. Never put credentials in Terraform variables.
The native database resource APIs support changes across replicas. Both approved
Google accounts have the same resource permissions. Cognito and rate limits
remain file-managed. By default the two model aliases also stay file-managed.

To transfer model ownership, first start an isolated gateway on the dedicated
database with the same hybrid config and omit only `llm.models`. Use its local
`PUT /api/config/resources/llm.model` collection endpoint with the rendered
baseline models wrapped as `{"resources":[{"value": ...}]}`. On a second
isolated task verify both aliases have database ownership and match the Mumbai
targets. Only then set `console_database.models_seeded = true` for the service.
Do not repeat the seed on redeploy or overwrite existing edits. Keep the
adapter aliases bedrock-chat and vertex-chat for existing callers.
### Native policies and metadata

On first deployment, start a private hybrid instance with the production
configuration and no public listener. Solo migrates the native request log
tables when database logging is enabled. Run `node runtime/policies.mjs`
beside that instance to review missing policies. Use `--apply` once to create
only absent guardrails and CORS resources. Both admins can edit these in
the native UI. Subsequent deployments retain the database versions. Refresh
Guardrails and Policies after saving and verify the effective configuration.

Run `solo/retention.sql` as the dedicated database owner before routing chat
to the new revision. This bounds metadata to 25,000 entries across tasks.
Each insert batch removes entries older than seven days, so idle periods
defer expiry until the next write. The counter assumes Solo only inserts
records. Rerun the script to reconcile after manual maintenance. Run
`solo/tests/retention.sql` only on a disposable, empty migrated database.
The shared pool remains at two connections per task. Analytics and Logs
start with new traffic. The platform page still reports per-task counts.
Keep database payload logging disabled. Never map credentials or content
into log attributes. Native pattern guards reject matching requests and
mask matching responses. Test with synthetic fixtures before editing.
These patterns cannot detect all sensitive information.

The Tesserix console copies usage metadata every 15 minutes and keeps it for
35 days. Run `solo/console-reader.sql` once with `psql` as the RDS admin to
grant its database role read access to those columns. `attributes_json` can
hold any mapped attribute, which is another reason never to map content.

### Connecting apps

Prefer calling the gateway from the product backend with its scoped Cognito
client. Never ship machine secrets to a browser. CORS grants no identity or
model permissions. For browser integrations with an authorized short-lived
token, add the exact HTTPS origin under LLM Policies, CORS. The adapter reads
effective policy for OPTIONS and POST on /v1/chat/completions only. It accepts
Authorization and Content-Type, exposes X-Request-Id and Retry-After when
configured and never permits cookies or wildcard origins. An origin without
an authorized token can complete preflight only. Native mobile and backend
clients without Origin still require an approved bearer. Keep the restricted
models and real family data out of application routing.

## Registry browser access

Build `runtime/Dockerfile.registry` from the runtime directory for linux/amd64.
Pin the resulting agentic-registry ECR digest in `registry.browser_image` and
keep the Go server image in `registry.image`. Only the browser adapter listens
on task port 8080. The registry trusts headers on 127.0.0.1:8081 exclusively.
Never bind that listener to a task interface. The adapter verifies the same
Cognito browser identity as the gateway, reconstructs the admin identity from
the verified subject and requires the registry origin on browser writes.
It forwards only the publisher key on the separate GitHub publication path.

After rollout, refresh /skills and a catalog detail URL. Check /v0/session
returns authenticated and admin for an approved Google login. Unsigned direct
requests must redirect to Cognito. Publisher access remains tenant scoped.

The gateway also serves live catalog reads through its existing Google session.
For example, open `https://agentgateway.tesserix.app/v0/agents?namespace=roamie`
or `https://agentgateway.tesserix.app/v0/skills?namespace=roamie`. The listener
rewrites the host and routes GETs to the same registry target group. Edit the
catalog in the registry. A subsequent read through the gateway sees the same
records without a sync job. This does not deploy agents, import Kubernetes
resources, or turn unreviewed catalog entries into active gateway routes.

## Mumbai model prices and routing

Use [the machine-readable rate card](runtime/models.json) for router estimates.
The keys are the chat aliases. Each entry names the regional model and standard
uncached text rates in USD per million tokens. The gateway uses the reviewed
aliases as its allowlist. Administrators can inspect or adjust custom rates
in [Costs](https://agentgateway.tesserix.app/llm/costs). The
[comparison calculator](https://agentgateway.tesserix.app/platform) uses the
versioned rate card from the deployed image. Update the file and deploy the
image when changing router prices. UI edits to the native catalog do not
rewrite the file.

Use expected token counts when ranking eligible models. After a request, use
the returned usage counts to estimate cost.

```js
const rate = rates[alias];
const usd = (usage.prompt_tokens * rate.input + usage.completion_tokens * rate.output) / 1e6;
```

Treat missing usage or unknown prices as unavailable. Include reasoning tokens
in output once. Cache discounts, multimodal input, service tiers, currency
conversion, taxes and infrastructure costs can change the final invoice.
The calculator does not store conversation history or aggregate spend. Check
AWS billing and Google Cloud Billing for actual charges.

* Keep `vertex-chat` for existing Roamie JSON schema requests. The other general-purpose
  aliases accept ordinary chat. Exclude both restricted aliases from automatic routing. Do not use them as schema fallbacks.
* Evaluate `bedrock-gemma-4b` and `bedrock-ministral-3b` for short extraction
  and summaries. Supply forecast data, venue details and opening times from
  tools. Never infer allergen safety from a menu description alone.
* Compare `bedrock-chat`, `bedrock-qwen-32b` and `vertex-flash-2-5` for
  routine planning. Consider `bedrock-gpt-oss-120b`, `bedrock-kimi-k2-5`
  or `vertex-flash` for complex itineraries with conflicting constraints.
  Validate results against real tasks before switching production defaults.

Pricing checked on 22 December 2026 against the
[AWS Mumbai price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonBedrock/current/ap-south-1/index.json)
and [Vertex AI pricing](https://cloud.google.com/vertex-ai/generative-ai/pricing).
Gemini 3.5 uses non-global rates. The gateway's OpenAI-compatible Vertex
adapter uses the native catalog's openai provider key for Google model IDs.

### Adding approved routes

Verify regional access with bounded requests before changing the allowlist.
After deploying the adapter and scoped IAM policy, use an isolated hybrid
gateway connected to the dedicated database, with no file-owned models, and
run `node runtime/catalog.mjs` in its network namespace. Review the missing
aliases, then use `node runtime/catalog.mjs --apply` during a quiet editing
window. This adds missing aliases and prices while retaining existing entries.
It does not reconcile changed prices or remove aliases. Verify the model IDs,
costs and signed chat requests through both replicas after deployment.

## Fe3dr production menu reviews

Provision the dedicated Cognito client with identity/fe3dr.yaml in the Platform
account. Keep the client secret in the Fe3dr production workload secret only.
Map its physical ID to clients["fe3dr-menu-production"] in the Solo deployment
inputs. The client may request only a structured vertex-chat review of one
inline JPEG, with at most 384 output tokens. Browser, audio and remote URL
inputs are denied. The Fe3dr ADK uploads a metadata-free thumbnail. Never
log request bodies or add the client to other product routes.

## On-demand Solo console inventory

Models, Providers and Platform usage offer Fetch live catalog. Opening the
view and routing agent requests never trigger discovery. Only a same-origin
POST from a verified console administrator can list models. Each task allows
one listing at a time with a minimum of one minute between starts.

The adapter fetches public Model Garden metadata from us-central1 and
asia-south1 and lists Mumbai Bedrock models and India profiles. Responses
use no-store. Closing the catalog discards the results. No S3 or database
reads or writes are needed for inventory. The historical bucket and policy
remain represented by solo/inventory.cfn.json. No catalog setup is required
for routing. Existing route records, usage logs and permissions are separate.

Platform usage reads the existing authenticated Solo log analytics endpoint
every minute. Its hour, day and week windows cover retained requests only.
Provider invoices may differ from Solo's estimates. The direct speech
endpoint bypasses Solo request logs and is outside this view.

## Cost-aware requests

Send `"model": "auto"` to the existing authenticated chat endpoint with an
explicit output limit. A single non-streaming user message of up to 2,048
UTF-8 bytes requesting at most 512 output tokens uses bedrock-gemma-4b.
Other ordinary text uses bedrock-chat. Structured and multimodal requests
start on vertex-chat and still pass the existing client, schema, and camera
rules. Speech and explicit model choices retain their existing routes.

These are static routing rules based on the reviewed rates and supported
formats. They do not measure prompt complexity or impose a spending cap.
The gateway makes no paid classification request and does not retry another
model after an error. The analytics view reports the actual selected alias.

### Fe3dr assisted onboarding in development

Use the separate Platform Cognito template `identity/fe3dr-development.yaml`.
Bind its reviewed physical client ID to `fe3dr-onboarding-development` in
both Solo authorization and the adapter machine map. Pin the ID hash in the
adapter release process after provisioning. Deploy the guard before enrollment.
Keep the generated credential in the development runtime secret only.
The client is limited to the Fe3dr-Onboarding-Agent draft prompt, kitchen
briefs or a single dish with one inline JPEG, and 384 output tokens on
vertex-chat. Grants, merchant identity and submission stay in the API.

Production reuses the existing Fe3dr chef-agent machine identity
`fe3dr-menu-production` for the same bounded drafting operation. The exact
system prompt selects the docket policy. Existing menu and editor operations
keep their separate checks. No new client or development credentials are needed.

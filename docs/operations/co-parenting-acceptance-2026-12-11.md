# Durable workflows and branded sign-in acceptance — 11 December 2026

Development account 737498657979, ap-south-1. Infrastructure implementation:
ffe9f18 (durability), dab1b5c (custom domain), eb8d39e (activation). Application
main 8959b13c73a4fce1289b5e6df1b4c466fd4a40c7 passed both
[Verify](https://github.com/kushwaha-samyak/co-parenting/actions/runs/48722997561)
and [Deploy development](https://github.com/kushwaha-samyak/co-parenting/actions/runs/48722997478).
The five deployed Lambda SHA-256 hashes matched locally built deterministic ZIPs.

Checks actually run: `scripts/check.sh`, `go test -race -tags=integration ./...`,
`go vet ./...`, `scripts/build-lambda.sh`, `actionlint`, deployment-order Python
tests, Terraform fmt/validate/test (8 tests). Full checks included generated
contract comparison, govulncheck, mobile typecheck/lint/Jest/Expo Doctor and
Swagger form/session tests. PostgreSQL fixtures ran only on scratch PostgreSQL.

The live read-only verifier connected with application/migrator credentials
through the SSM tunnel using verified TLS. It checked all seven canonical ledger
entries and checksums, required tables, eight capture triggers and runtime
privileges. The ledger retains both full filenames
0006_combined_document_delivery.sql and 0006_profile_photos.sql from concurrent
releases; these are distinct immutable migration identities. Never rename them.
The actual worker login was separately checked for its isolated database/role,
no communication-schema access and no event-actor rewrite or activity DDL rights.

Live synthetic test:

- Swagger Google session submitted message 8136e9013233d3e3edb0eff9deb4c512
  using idempotency key durability-20261211-0537. Original and replay returned 201
  with the same identity. No external communication subscription exists.
- Before activation, SQL event 1 was pending, attempt 0, activity count 0. A private
  dispatch published one event reference through SNS into encrypted FIFO SQS;
  one visible queue message remained while the consumer was disabled.
- After activation, Standard execution event-1-attempt-1 succeeded through
  RecordActivity → IsActive → ConfirmDelivery → Delivered. SQL state became
  completed, attempt 1, activity count exactly 1.
- Publishing the same reference with a distinct SNS deduplication ID was safely
  consumed. SQL activity count remained 1; only one Standard execution existed;
  queue visible and in-flight counts returned to 0.
- A direct private starter invocation with a malformed reference returned its
  message ID in batchItemFailures. It did not acknowledge the poison payload.
- CloudWatch OutboxPending metric was observed at 1 during the paused test.
  Schedule and SQS mapping are enabled; workers use the existing dedicated
  private subnets and runtime security group in vpc-0bdd0f13b1cb22fdd.

Branded auth:

- Google web-client configuration saved the exact custom /oauth2/idpresponse
  callback without changing client secrets. Cognito domain is ACTIVE; DNS and
  certificate validation passed. Only the certificate is in us-east-1.
- HTTPS authorization returned 302 to Google with the custom callback.
- Simulator public configuration now uses auth.co-parenting-dev.tesserix.app.
  The iOS sign-in prompt showed that hostname and Google's page displayed
  “to continue to tesserix.app.” Native credential entry/login completion was
  not performed in this verification.
- A real desktop Google login through the custom domain returned to Swagger.
  GET /api/v1/activity returned 200 with event 1; an unavailable workspace header
  returned 404; clearing that header restored the authorized 200 result.

API writes remain synchronous SQL commits; the activity projection is eventual.
Retry exhaustion/redrive, rollback atomicity, duplicate effects and lease recovery
were tested locally against restricted database roles. DLQs, retention, jittered
workflow retries and alarms are deployed; live DLQ exhaustion/managed redrive was
not fault-injected. CloudWatch alarms have no outbound action destination.

Bootstrap/activation plans excluded unrelated concurrent log retention and user
claim/provider changes. No unrelated resource was replaced or deleted. Initial
workflow apply added 34 resources and updated only deployment IAM and connection
budget; auth bootstrap added 5 resources; final activation updated only the API
sign-in environment, relay schedule and queue mapping.

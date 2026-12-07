# Inventory template

Copy into the product's `docs/aws-migration.md` and fill in **before any infra**. Every row
needs an answer, even if the answer is "none". Sources: the product repo, its manifests in
`tesserix-k8s` (Deployments, CronJobs, ExternalSecrets, Istio VirtualServices), its Kargo
pipeline, and the running cluster.

## 1. Services

| Service | Language / framework | GKE workload (Deployment, CronJob, Job) | Replicas | Ports | Public? | Target (see 02) |
|---|---|---|---|---|---|---|

Note anything that keeps state in memory or on local disk, runs a long-lived loop, or must be a
single instance (in-process cron, leader election).

## 2. Data stores

| Store | Kind (CNPG Postgres, Redis, Qdrant, Firestore, …) | Databases / schemas | Size | Extensions | Who connects (role) |
|---|---|---|---|---|---|

Also: migrations tool and how they run today; anything that writes across product databases.

## 3. Object storage

| Bucket | Public or private | Served how (direct GCS URL, CDN) | What writes, what reads | Size / object count |
|---|---|---|---|---|

Also: URLs stored in database rows that point at the bucket (they need rewriting), signed URL use.

## 4. Async and scheduled work

| Thing | Kind (Pub/Sub, NATS, outbox, CronJob, in-process ticker) | Producer | Consumer | Delivery guarantee needed |
|---|---|---|---|---|

## 5. Identity and access

- Sign-in provider today (Zitadel project/app ids, Google, others) and every place a user id
  from it is stored.
- How roles and permissions are held (OpenFGA, tables, claims).
- Service-to-service auth (shared secrets, mTLS, Istio).
- Mobile apps: which sign-in flow, bundle ids, deep links/redirect URIs.

## 6. Secrets

| Name in the app | OpenBao path | Shared with another product? | Consumers | Target SSM path |
|---|---|---|---|---|

## 7. Outbound integrations

| Provider | Purpose | Credential (row in 6) | Region or IP allowlists on their side |
|---|---|---|---|

Email (provider, sending domain, DKIM), push (FCM/APNs), payments, shipping, tax, analytics, AI.

## 8. Inbound webhooks

| Provider | URL today | Signature scheme | Where it's registered (dashboard, API at runtime) |
|---|---|---|---|

Webhooks registered at runtime by the app (per tenant) need the new public base URL in config,
or development will register itself over prod's endpoint.

## 9. Domains and edge

| Hostname | Points at today | TLS | Cloudflare proxied? | Owner of the zone |
|---|---|---|---|---|

Also: custom domains for tenants, wildcard hosts, redirects, CSP and CORS origins that name hosts.

## 10. GCP-only code paths

Grep the code for `cloud.google.com/go`, `@google-cloud/`, `storage.googleapis.com`,
`metadata.google.internal`, `GOOGLE_APPLICATION_CREDENTIALS`, Workload Identity, `k8s.io` clients,
and Istio headers. For each hit: what it does, and its AWS replacement or "drop".

## 11. Observability

Logs (where read today), metrics, alerts and where they go (Slack channel), uptime checks,
error tracking (Sentry project).

## 12. CI/CD

Build (GitHub Actions, Cloud Build), image registry, deploy (Kargo, Atlantis), environments,
required checks.

## 13. Compliance and copy

Pages that name a hosting provider, region or sub-processor (privacy, sub-processors, DPA,
security page, app store privacy labels). They change at cutover, with the owner's approval.

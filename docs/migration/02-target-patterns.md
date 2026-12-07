# Target patterns

What each GKE piece becomes. Deviate when the product needs to, and write the reason in its
runbook. Reference implementation: `mark8ly/infra/aws/sst.config.ts`.

| On GKE | On AWS | Notes |
|---|---|---|
| Next.js app (Deployment) | SST `Nextjs` (OpenNext on Lambda + CloudFront) | Apps sharing a wildcard host share one SST `Router`: CloudFront lets one distribution hold `*.<base>`. Longest host pattern wins. |
| Go/Node HTTP API | Lambda behind the Lambda Web Adapter, **IAM-only function URL** | Callers (the Next.js servers) sign with SigV4 using their own role. No public API URL unless a client outside AWS needs one. |
| Background loops, outbox drainers, in-process crons | One SST `Service` on ECS Fargate (arm64) | Keep it at one task if crons run in-process. Set `RUN_WORKERS=false` on the API Lambdas so loops run only here. |
| Kubernetes CronJob / Job | SST `Task` (Fargate), run by schedule or by hand | Migrations are a Task run from CI after deploy. |
| CNPG Postgres | RDS Postgres (t4g to start), in private subnets | One login role per consumer. The master user is the migration user; no app reads its credentials. `pg_stat_statements` etc. need `rds_superuser`. |
| Redis | ElastiCache Serverless, or drop it | Check what it's really used for first; mark8ly needed none. |
| GCS public bucket | S3 behind CloudFront (`cdn.<base>`), `access: "cloudfront"` | Rewrite stored URLs after copying. |
| GCS private bucket | S3 private bucket, presigned URLs only | Anything user-uploaded and private, and internal files (CSV imports) go here, never behind the CDN. |
| Zitadel | Cognito user pool per audience, app clients without a secret, `USER_PASSWORD_AUTH` checked server-side | Map old user ids in an `auth_identities` table; link existing users with a one-off Task that sends each a reset code. |
| OpenFGA | Roles in Postgres tables | Import tuples once with a Task; idempotent. |
| OpenBao | SSM SecureString | See principles. Runtime read: the Parameters and Secrets Lambda extension (`SSM_ENV`), or ECS `secrets` from parameter ARNs. |
| SendGrid / Resend from GKE | **Resend** (`noreply@<domain>`), SES kept configured as backup | SES starts in the sandbox; request production access from the prod account early. Cognito codes go through a `customEmailSender` Lambda + KMS key so they also use Resend. |
| Resend webhook to a GKE host | A route in the product's own web app that forwards the raw body to the API | The API host on AWS is not public; forward through the app, svix headers untouched. |
| Pub/Sub | SNS + SQS, or EventBridge | |
| FCM / APNs | Unchanged | Credentials move to SSM. |
| Istio VirtualService / Ingress | CloudFront + Route 53 (zone in this repo), Cloudflare in front where it already is | |
| Cloud Monitoring alerts to Slack | CloudWatch alarms → SNS → Slack | Alarms exist before prod cutover, not after. |
| Cloud Logging | CloudWatch Logs | Set retention on every log group. |
| GHCR images + Kargo | SST builds and pushes to ECR; GitHub Actions deploys | `deploy-aws.yml`: runs after CI on main, OIDC into `github-deploy`, `sst deploy`, migrations, then forces a new Backend deployment. |

## Network

The VPC and NAT come from this repo's `modules/network`. Private subnets for RDS and Fargate.
The NAT instance has SSM, which is also the way into RDS:

```sh
aws ssm start-session --target <nat-instance-id> \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters host=<dbHost>,portNumber=5432,localPortNumber=15432
```

## Domains

Development runs on `dev.<domain>`, delegated from Cloudflare to a Route 53 zone (NS records,
DNS only). Prod keeps its apex in Cloudflare; at cutover the records move to the AWS targets.

## SST config conventions

- `stage → account` map at the top; refuse a mismatch.
- `const ssmPrefix = "/<product>/<stage>"`, and one map of env name → parameter name per
  consumer, so permissions are generated from the same list the code reads.
- Every IAM statement names resources; no `*` beyond what an AWS API requires.
- Dev-only guards (`EMAIL_RECIPIENT_ALLOWLIST`) throw if their input is missing on development.

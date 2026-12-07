# Phases

Work through them in order. A phase is done when its exit check has been seen working, not
when its code is merged. Record the date each phase finished in the product runbook.

## 0. Inventory

Fill in [01-inventory.md](01-inventory.md). Decide the target for each row.

**Exit:** every row answered; GCP-only code paths listed with a replacement each; the owner has
read the list of what changes for users (sign-in, emails, URLs).

## 1. Foundation for the product

In this repo: add the product's repo and GitHub environments to `accounts/` (deploy role), its
development DNS zone and delegation, and any new SCP exception.

**Exit:** a GitHub Actions job in the product repo's `development` environment can assume
`github-deploy`.

## 2. Development stack up

`infra/aws/sst.config.ts`, deploy workflow, RDS, buckets, parameters, migrations. Restore a prod
copy and run the safety script. Copy media and rewrite its URLs.

**Exit:** row counts per table match the source; migrations find nothing to apply; the Backend
task is steady; the apps load on `dev.<domain>`.

## 3. UI and API working

Every page loads with real data; API calls from the web apps succeed.

**Exit:** a walk through the main flows (browse, cart, checkout in test mode, admin lists and
edits) with no 5xx in the API logs. Startup logs have no unexplained "disabled"/"not configured".

## 4. Sign-in

Cognito pools, users linked, roles imported, Google sign-in, every role checked.

**Exit:** owner, admin, staff and viewer each sign in and see exactly what their role allows; a
password reset code arrives.

## 5. Email, payments, webhooks

Resend sending (with the dev allowlist), Cognito codes through the custom sender, Resend events
forwarded, payment webhooks received and verified, runtime-registered webhooks pointing at the
development host.

**Exit:** each email type seen in an inbox; a test payment completes end to end; Resend shows
200s to the webhook.

## 6. Background work and alerts

Crons, outbox drainers, scheduled Tasks; CloudWatch alarms → Slack.

**Exit:** each cron seen running in its logs; a deliberately tripped alarm reaches Slack.

## 7. Mobile

Mobile sign-in moved to Cognito, mobile API routes on, push working. App store builds pointed
at the development stack for testing.

**Exit:** a test build signs in and completes its main flow against development.

## 8. Prod stack

Same config, `--stage production`, in the prod account: parameters, SES production access,
Google OAuth client for prod, alarms, required reviewer on the GitHub environment. No traffic.

**Exit:** prod stack deploys from CI, starts clean on an empty database, alarms are live.

## 9. Rehearsal

The full [cutover runbook](04-cutover-runbook.md) against development, with a fresh prod copy,
timed.

**Exit:** the runbook ran top to bottom without improvising; every step has a duration; rollback
was tried.

## 10. Cutover

The runbook against prod.

**Exit:** the post-cutover checks pass; the soak period starts.

## 11. GKE removal

After the soak period: snapshot GKE volumes and the database, delete the product's workloads
and secrets from GKE and OpenBao, remove its manifests and Kargo pipeline, update the legal
pages.

**Exit:** no workload, secret, DNS record or alert still points at GKE for this product; the
snapshot names are in the runbook.

# Gotchas

Things that cost time on an earlier product. Add to this list; don't delete from it.

## Tooling

- **SST can't follow the `aws login` profile chain.** Export credentials first:
  `eval "$(aws configure export-credentials --profile tesserix-development --format env)"`.
  If that says the session expired, `aws login --profile tesserix-mgmt` must be completed in the
  browser before it takes effect.
- **`sst diff` builds every app.** A local build failure (missing `node_modules`) stops the diff
  partway; resources before it in the output are still valid. CI builds clean.
- **Dev guards fail locally** when their input comes from a CI secret. Pass a placeholder for a
  diff (`DEV_RECIPIENTS='["diff-only@example.com"]'`); never deploy with it.
- **AWS Chatbot calls are denied by the org SCP** in member accounts; manage Slack routing from
  where the SCP allows it.

## IAM and KMS

- **A KMS key's default policy trusts only the account.** A service that encrypts with it on your
  behalf (Cognito's custom email sender) needs its own statement in the key policy, scoped with
  `aws:SourceAccount` and `aws:SourceArn`. IAM permissions on the Lambda are not enough.
- **Lambda function URLs with IAM auth need both `lambda:InvokeFunctionUrl` and
  `lambda:InvokeFunction`** since AWS's late-2025 change.
- SST's bucket `link` grants `s3:*`; grant object actions on the bucket ARN instead.

## Email

- **SES sandbox** only delivers to verified recipients, and production access was refused for a
  young domain before. Send through Resend from day one; request SES production access from the
  prod account in parallel.
- **Cognito sends its own codes** (sign-up, forgot password) outside the app's mail path. Without a
  `customEmailSender` they go through SES (sandbox) or Cognito's default sender.
- **A dev stack with prod data will email real customers** unless every send path checks the
  allowlist: the API's sender, the platform notifier, and the Cognito sender Lambda.
- **A webhook route that exists on the API is not reachable** if the API has no public host on
  AWS. Forward through the web app, and check which API engine actually mounts the route.

## Code that turns itself off

On the first mark8ly stack these logged a warning and carried on:

- CSV import: GCS-only object store ("no GCS bucket configured").
- Team and account routes for mobile: tied to the old platform API and Zitadel.
- Kubernetes provisioning, OpenFGA-dependent paths.

Grep startup logs for `disabled|not configured|skipped|unavailable` on every new stack.

## Routing and hosts

- **One CloudFront distribution per wildcard alias.** Apps sharing `*.<base>` must share a
  Router; host patterns become regexes and the longest wins (a store slug ending in `admin`
  lands on the admin app).
- **Bare-host 404s by design**: a link to `/` or `/login` on a host that only serves tenant
  subdomains will 404. Logos on auth pages should go to the marketing site.

## Data

- Encrypted columns need **prod's encryption key** on any stage holding prod data.
- `CREATE EXTENSION` lines in dumps fail for non-`rds_superuser` roles; create the extension as
  the master user and strip the line.
- After restoring, ECS may stay on an old task definition that a rollback left behind;
  `--force-new-deployment` doesn't move it. Point the service at the newest revision explicitly.

## CI

- Integration tests can fail on a Postgres deadlock while truncating between tests. Re-run the
  failed job once; investigate if it repeats.

# Principles

These hold for every product. A product's runbook may add rules; it may not drop these.

## Accounts and regions

- **ap-south-1 (Mumbai) only.** The org SCP (`org/policies/region-restriction.json`) denies the
  rest, apart from global services. If a feature needs another region, change the SCP in this
  repo first, on purpose.
- **Stages are accounts.** `prod` and `development` are separate member accounts; `platform`
  holds shared services. A stage never reaches into another stage's account.
- **Development is disposable.** It can be torn down and rebuilt from the product's SST config
  and the runbook. Anything that cannot be rebuilt that way is a gap in the runbook.
- **Humans** sign in with `aws login --profile tesserix-mgmt` and chain into member accounts.
  Never the root user, never long-lived access keys.
- **CI** deploys through GitHub OIDC into the `github-deploy` role
  ([modules/github-deploy](../../modules/github-deploy/main.tf)), which trusts one repo and one
  GitHub environment. Add the product to `accounts/` before its first deploy. `production` has a
  required reviewer.

## Infrastructure as code

- This repo holds only what every product shares: org, accounts, guardrails, identity, network,
  DNS zones, deploy roles.
- Each product deploys itself with **SST** from `infra/aws/` in its own repo, and its config
  refuses any account other than the one mapped to the stage.
- No console-created resources that code depends on. Exceptions are secrets (below) and
  one-time account settings; write each one down in the product runbook.

## Secrets

- **SSM Parameter Store SecureString** under `/<product>/<stage>/<name>`; tenant-owned under
  `/<product>/<stage>/tenants/<tenant-id>/<name>`.
- Values go in through the **console or stdin**, never as `--value` on a command line, and
  never in env files, Lambda env in plain text, source, logs or chat.
- Each function and task reads **only the paths it uses**. No wildcards over `/<product>/*`.
  App roles never get `ssm:PutParameter`/`DeleteParameter` and never read the migration
  user's database credentials.
- **Moving from OpenBao is copy-only**: copy the value unchanged, prove every consumer reads it
  from SSM, then retire the OpenBao entry. Do not rotate during the move. Rotation is its own
  change, later.
- A secret shared with another product (the Resend key is shared with homechef) is noted in
  both runbooks, so retiring or rotating it is planned across both.

## Data

- **Development may hold a copy of prod data** for realistic testing. When it does:
  - outbound email goes only to an allowlist of team addresses (`EMAIL_RECIPIENT_ALLOWLIST`,
    fed from the `DEV_RECIPIENTS` GitHub environment secret, never in git);
  - live payment configs and merchant webhooks are switched off by a safety script right
    after each restore;
  - the encryption key for encrypted columns must be prod's, or the data can't be read.
- **Prod database reads** need the owner's approval each time.
- Personal addresses and customer data never go in git, PRs, or requests to outside services.

## Cutting over

- **Rehearse on development first**, with a fresh prod copy, timing every step.
- **GKE stays able to take traffic back** until AWS has run prod cleanly for the agreed soak
  period. GKE is turned off only after that, and its data is snapshotted first.
- One product at a time.

## Working rules

- Verify at the far end: a deploy that succeeded proves nothing until the feature is seen working
  (the email arrives, the webhook is received, the job writes its row).
- A feature that switches itself off on AWS (logs "disabled", "not configured", "skipped") is a
  bug until shown to be intentional. Search the startup logs for these on every new stack.
- No AI attribution in commits or PRs.

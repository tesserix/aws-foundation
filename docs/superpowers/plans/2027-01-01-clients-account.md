# Clients account and YES Hospital move — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Create a `clients` AWS member account and bring YES Hospital up in it at `https://yes-hospital.tesserix.app`, with nothing YES Hospital-related left in prod.

**Architecture:**
- The new account is added to `org/`, gets the free security baseline
  (`security/clients/`) and a GitHub deploy role (`accounts/`).
- YES Hospital's existing SST app is repointed from the prod account to the
  clients account, and its CloudFront distribution is protected by the
  CloudFront Free flat-rate plan's WAF in place of a paid web ACL.
- Tasks 1–5 are code changes, reviewed as PRs. Task 6 is the operational
  cutover, with owner go-ahead gates.

**Tech Stack:**
- Terraform ≥ 1.10 with the AWS provider `~> 6.x`, and `terraform test` with
  mock providers
- SST 4.17.2, OpenNext 4.2.2
- GitHub Actions OIDC and Cloudflare DNS

**Spec:** `docs/superpowers/specs/2027-01-01-clients-account-design.md`

## Global Constraints

- Region `ap-south-1` only.
- Account name `clients`, email `aws-clients@tesserix.app`.
- Existing account IDs: prod `838547582458`, platform `916521377677`,
  development `737498657979`, management `329930151578`.
- YES Hospital's OIDC subject prefix is
  `repo:tesserix@263674381/yes-hospital@1143152479`, in GitHub environment
  `production` only.
- The Cloudflare account ID for SST is `6fe6e1aa18c221b529ce76c9631ba4e0`, set
  as `CLOUDFLARE_DEFAULT_ACCOUNT_ID`.
- Domain `yes-hospital.tesserix.app`. CMS `https://cms.tesserix.app`. CMS
  media host `media.cms.tesserix.app`.
- There is no `shared/clients/` stack, no VPC and no Postgres in this slice.
- No AI attribution in commits or PRs.
- Plans that touch prod, the Cloudflare record or the org need the owner's
  go-ahead before apply.
- `terraform plan` for `accounts/` must show no change to mark8ly's prod trust
  or to the development and platform roles.

## Review Focus

- **Stale prod trust:** if yes-hospital is left in `github_prod`, it could
  still deploy into prod. Task 3's test asserts the prod trust list no longer
  contains it.
- **Wrong account in SST:** deploying with prod credentials must fail. Task 5
  keeps `allowedAccountIds` pinned to the clients ID, and the Task 5 step 4
  check greps that prod's ID is gone.
- **WAF detached on redeploy:** a later `sst deploy` can silently remove the
  Free plan's ACL. Task 6 step 9 redeploys and checks that the ACL is still
  attached.
- **Secret leakage:** copying the CMS webhook secret must never print it.
  Task 6 step 4 pipes the value without echoing it.
- **Missing CMS content:** the site deploys but renders empty pages. Task 6
  step 5 checks the tenant before cutover and stops if it is missing.

---

### Task 1: Add the `clients` account to the org

**Files:**
- Modify: `org/terraform.tfvars` (the `accounts` map)
- Create: `org/tests/accounts.tftest.hcl`

**Interfaces:**
- Produces: `aws_organizations_account.member["clients"]`, whose ID is read
  after apply (`terraform output`, or `aws organizations list-accounts`) and
  used by Tasks 2, 3, 5 and 6 as `CLIENTS_ID`.

- [ ] **Step 1: Write the failing test** `org/tests/accounts.tftest.hcl`:
  - Copy the `mock_provider` and `override_resource` preamble from
    `org/tests/console-costs.tftest.hcl`.
  - Set `variables { accounts = { clients = { email = "aws-clients@tesserix.app" } } ... }`
    plus the same synthetic IDs.
  - Add `run "clients_account_is_never_closed_on_removal"` (`command = plan`),
    asserting:
    - `aws_organizations_account.member["clients"].close_on_deletion == false`
    - `aws_organizations_account.member["clients"].email == "aws-clients@tesserix.app"`
- [ ] **Step 2: Run** `cd org && terraform init -backend=false && terraform test -filter=tests/accounts.tftest.hcl`.
  Expected: PASS. This test guards existing behaviour for the new key. If it
  fails, fix the test, not `main.tf`.
- [ ] **Step 3: Add** `clients = { email = "aws-clients@tesserix.app" } # apps Tesserix hosts for clients`
  to `accounts` in `org/terraform.tfvars`.
- [ ] **Step 4: Run** `terraform test`. Expected: all org tests pass.
- [ ] **Step 5: Commit**: `git add org/ && git commit -m "feat(org): add the clients member account"`

### Task 2: Security baseline stack for the clients account

**Files:**
- Create: `security/clients/main.tf`, a copy of `security/production/main.tf`
  with these changes:
  - `key = "security/clients/terraform.tfstate"`
  - `allowed_account_ids = ["<CLIENTS_ID>"]`
  - `environment = "clients"` in `default_tags`
- Modify: `security/README.md` (stage table: add a `Clients | <CLIENTS_ID> | ap-south-1 | clients` row)

**Interfaces:**
- Consumes: `CLIENTS_ID` from Task 1.

If Task 1 is not applied yet, use the placeholder `000000000000`, marked with
a `# TODO(cutover): real clients account ID` comment. Task 6 step 2 replaces
it before apply.

- [ ] **Step 1:** Create the file as above.
- [ ] **Step 2: Run** `cd security/clients && terraform init -backend=false && terraform validate`. Expected: `Success! The configuration is valid.`
- [ ] **Step 3: Run** `cd modules/free-account-security && terraform test`. Expected: PASS (module unchanged).
- [ ] **Step 4: Commit**: `git commit -m "feat(security): baseline for the clients account"`

### Task 3: Deploy role in the clients account; remove YES Hospital from prod

**Files:**
- Modify: `accounts/main.tf`:
  - `local.account_ids`: add `clients = "<CLIENTS_ID>"`, with the same
    placeholder rule as Task 2.
  - Add `provider "aws" { alias = "clients" ... }`, the same shape as the
    `prod` alias.
  - Add `module "github_clients"` with:
    - `source = "../modules/github-deploy"`
    - `providers = { aws = aws.clients }`
    - `github_org = local.github_org`
    - `repos = ["yes-hospital"]`
    - `environments = ["production"]`
    - `repository_subject_prefixes = { yes-hospital = "repo:tesserix@263674381/yes-hospital@1143152479" }`
  - `module "github_prod"`: set `repos = ["mark8ly"]` and delete its
    `repository_subject_prefixes`.
  - `output "deploy_role_arns"`: add `clients = module.github_clients.role_arn`.
- Create: `accounts/tests/deploy-trust.tftest.hcl`

**Interfaces:**
- Produces: the role `arn:aws:iam::<CLIENTS_ID>:role/github-deploy`, used in
  Task 6 step 3.

- [ ] **Step 1: Write the failing test** `accounts/tests/deploy-trust.tftest.hcl`:
  - Set up `mock_provider "aws"` for each alias (`prod`, `platform`,
    `development`, `clients`) and `mock_provider "cloudflare"`.
  - Use `override_data` for `data.aws_ssm_parameter.shared_development_vpc`
    with `value = "vpc-synthetic"`.
  - `run "clients_role_trusts_only_yes_hospital_production"` (`command = apply`):
    the trust `sub` list of
    `module.github_clients.aws_iam_role.deploy.assume_role_policy` equals
    `["repo:tesserix@263674381/yes-hospital@1143152479:environment:production"]`.
  - `run "prod_role_no_longer_trusts_yes_hospital"` (`command = apply`): the
    prod `sub` list equals `["repo:tesserix/mark8ly:environment:production"]`.
- [ ] **Step 2: Run** `cd accounts && terraform init -backend=false && terraform test`.
  Expected: FAIL. `module.github_clients` is not declared, and the prod list
  still contains yes-hospital.
- [ ] **Step 3:** Make the `accounts/main.tf` changes listed above.
- [ ] **Step 4: Run** `terraform test`. Expected: both runs PASS.
- [ ] **Step 5: Run** `cd modules/github-deploy && terraform test`. Expected: PASS.
- [ ] **Step 6: Commit**: `git commit -m "feat(accounts): deploy YES Hospital into the clients account, not prod"`

### Task 4: Local profile and foundation docs

**Files:**
- Modify: `README.md`:
  - Stacks and accounts paragraph: add `clients` (apps Tesserix hosts for
    clients).
  - CLI profile line: add `tesserix-clients`.
  - "Deploying from GitHub" table: add `| clients | yes-hospital | production |`.
- Local only, not committed: `~/.aws/config` gets `[profile tesserix-clients]`
  with `source_profile = tesserix-mgmt`,
  `role_arn = arn:aws:iam::<CLIENTS_ID>:role/OrganizationAccountAccessRole`
  and `region = ap-south-1`.

- [ ] **Step 1:** Edit the README as above.
- [ ] **Step 2: Commit**: `git commit -m "docs: list the clients account and its deploy trust"`
- [ ] **Step 3:** Open a PR for Tasks 1–4 against `main`, including the
  design and this plan. **Do not apply anything.**

### Task 5: Repoint the YES Hospital SST app (repo `tesserix/yes-hospital`)

Work in `/Users/mayu/Projects/tesserix-aws/yes-hospital`, on a new branch off
`origin/main`. Not the local `aws` branch.

**Files:**
- Modify: `infra/aws/sst.config.ts`:
  - `ACCOUNT = "<CLIENTS_ID>"`
  - The local profile becomes `"tesserix-clients"`.
  - Delete the `wafArn` SSM read and the `$transform(sst.aws.Cdn, …webAclArn…)`
    block.
  - Add a `transform.cdn` on the site that sets Pulumi
    `ignoreChanges: ["webAclId"]` on the distribution.
  - Update the header comment to say clients account and CloudFront Free plan.
- Modify: `.github/workflows/deploy-aws.yml`:
  - Job `env`: add `CLOUDFLARE_DEFAULT_ACCOUNT_ID: 6fe6e1aa18c221b529ce76c9631ba4e0`.
  - Change the comments naming the prod account or role to the clients account.
- Modify: `infra/aws/README.md`:
  - Change the account ID, role ARN and the "prod account" wording.
  - Replace the shared WAF sentence with the Free plan subscription step.

- [ ] **Step 1:** Make the edits.
- [ ] **Step 2: Run** `cd infra/aws && npm ci && npx sst install --stage production && npx tsc --noEmit`. Expected: no type errors.
- [ ] **Step 3: Run** `npm ci && npm test` at the repo root. Expected: PASS.
- [ ] **Step 4: Run** `grep -rn "838547582458\|cloudfront-web-acl-arn\|tesserix-prod" infra .github`. Expected: no matches.
- [ ] **Step 5: Run** `actionlint .github/workflows/deploy-aws.yml`, if available. Expected: no errors.
- [ ] **Step 6: Commit and open a PR. Do not merge**: `git commit -m "feat(infra): deploy to the clients account behind the CloudFront Free plan"`

### Task 6: Cutover (operational, in order, owner gates marked ⛔)

- [ ] **Step 1 ⛔:** Confirm the mailbox `aws-clients@tesserix.app` receives
  mail. Merge the Task 1–4 PR. Run `cd org && terraform plan`. Expected: only
  `aws_organizations_account.member["clients"]` is created. Apply it, then
  record `CLIENTS_ID`.
- [ ] **Step 2:** Replace the placeholders from Tasks 2, 3 and 5 with
  `CLIENTS_ID` in one follow-up commit in each repo, and add the local
  profile. Run `aws sts get-caller-identity --profile tesserix-clients`.
  Expected: the account is `CLIENTS_ID`.
- [ ] **Step 3 ⛔:**
  - Run `terraform plan` in `security/clients/` and apply it.
  - Run `terraform plan` in `accounts/`. Expected: the clients provider,
    OIDC provider and role are created; only the `sub` list of prod's
    `github-deploy` trust changes; nothing else. Apply.
  - Set GitHub `production` environment variable `AWS_DEPLOY_ROLE_ARN` to
    `arn:aws:iam::<CLIENTS_ID>:role/github-deploy`:
    `gh variable set AWS_DEPLOY_ROLE_ARN --env production -R tesserix/yes-hospital --body <arn>`
- [ ] **Step 4:** Copy the webhook secret without printing it:
  ```sh
  ( v="$(aws ssm get-parameter --profile tesserix-prod --name /yes-hospital/production/cms-webhook-secret --with-decryption --query Parameter.Value --output text)" \
    && aws ssm put-parameter --profile tesserix-clients --name /yes-hospital/production/cms-webhook-secret --type SecureString --value "$v" >/dev/null )
  ```
  Check: `aws ssm describe-parameters --profile tesserix-clients --parameter-filters Key=Name,Values=/yes-hospital/production/cms-webhook-secret` lists it.
- [ ] **Step 5:** Check that YES Hospital content exists in
  `cms.tesserix.app`: the tenant, pages, doctors, specialities and media.
  **If it is missing, stop and ask the owner.** Set
  `gh variable set CMS_MEDIA_HOST --env production -R tesserix/yes-hospital --body media.cms.tesserix.app`.
- [ ] **Step 6 ⛔:** Delete the stale Cloudflare DNS record
  `yes-hospital.tesserix.app`, which points at GKE. The site is already down
  (530).
- [ ] **Step 7 ⛔:** Merge the Task 5 PR. Approve the `production`
  environment deploy. Expected: the `Deploy (AWS)` run succeeds.
- [ ] **Step 8:**
  - In the clients account's CloudFront console, subscribe the new
    distribution to the **Free** plan.
  - Enable up to 5 rules: AWS managed Common, KnownBadInputs and
    IpReputation, plus the IP rate limit.
  - Before subscribing, confirm the account is not on the AWS Free Tier. If
    the plan is unavailable, **stop and ask the owner** (fallbacks are in the
    spec).
- [ ] **Step 9:** Re-run `Deploy (AWS)` with `workflow_dispatch`. Then run
  `aws cloudfront get-distribution-config --profile tesserix-clients --id <ID> --query DistributionConfig.WebACLId`.
  Expected: not empty, so the ACL survived the redeploy.
- [ ] **Step 10:** Verify:
  - `curl -sI https://yes-hospital.tesserix.app` returns `200`, with
    `via: … CloudFront`.
  - Home, a speciality page and a doctor page render CMS text and images.
  - Publishing a change in the CMS reaches the site through the webhook.
- [ ] **Step 11 ⛔:** Delete the prod parameter:
  `aws ssm delete-parameter --profile tesserix-prod --name /yes-hospital/production/cms-webhook-secret`.
  Then check that nothing tagged `sst:app=yes-hospital` exists in prod.
- [ ] **Step 12:** Update the spec's "Current state" with the outcome and the
  real account ID. Commit.

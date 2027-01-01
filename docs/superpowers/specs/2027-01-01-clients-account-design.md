# Clients account and YES Hospital move — design

## Why

Tesserix builds and hosts apps for other people: co-parenting, Mothers Den,
YES Hospital's website and Beauty & Cruor's portfolio. Today they are mixed
into Tesserix's own accounts. Co-parenting lives in `development`, Mothers
Den's admin has a CloudFront distribution in `prod`, and YES Hospital is
trusted to deploy into `prod`. A client's mistake, bill or outage can land
next to mark8ly's production.

The owner wants:

- one AWS account that holds all client work, kept apart from Tesserix
  products
- to see what each client really costs, and later to charge them (a flat
  monthly hosting fee plus AI usage)
- central control from the console, including kill switches

This design covers the first slice: the account, and YES Hospital as its
first tenant. Beauty & Cruor comes next, in its own design.

## Outcome (2027-01-01)

- YES Hospital runs in the clients account (326820228159), distribution
  `E18ZZ0OJ993NS1`, behind the Cloudflare proxy with the `x-origin-verify`
  check. Nothing is left in prod.
- The 530 was the `*.tesserix.app` tunnel wildcard, not a stale record.
- The CMS publish webhook is off: Cloudflare Bot Fight Mode challenges the
  CMS's calls from AWS. Published content reaches the site within the 60s
  revalidate. Turning the webhook back on needs Bot Fight Mode off for the
  zone, or a direct unproxied hostname for the webhook.
- The site's CMS query now percent-encodes its `where[...]` filter:
  cms.tesserix.app on AWS answers 400 to raw brackets (yes-hospital PR #8).

## Current state (checked 2027-01-01, before the move)

- **YES Hospital is down.** `yes-hospital.tesserix.app` returns HTTP 530 from
  Cloudflare: the record still points at the old GKE origin, which no longer
  answers.
- The repo `tesserix/yes-hospital` already has, on `main`, an SST app
  (`infra/aws/sst.config.ts`, one `sst.aws.Nextjs` site on OpenNext, arm64) and
  a deploy workflow (`.github/workflows/deploy-aws.yml`). Both hard-code the
  prod account `838547582458` and the `tesserix-prod` profile.
- The last deploy (2026-12-18) failed before creating anything: "The
  Cloudflare Account ID was not able to be determined from this token". The
  fix is already used by `tesserix-cms` and `tesserix-home`: set
  `CLOUDFLARE_DEFAULT_ACCOUNT_ID: 6fe6e1aa18c221b529ce76c9631ba4e0` in the
  deploy job's `env`.
- The only YES Hospital resource in prod is the SSM SecureString
  `/yes-hospital/production/cms-webhook-secret`.
- `accounts/main.tf` trusts `yes-hospital` in `module.github_prod`, with a
  pinned subject prefix `repo:tesserix@263674381/yes-hospital@1143152479`.
- The site reads content from `cms.tesserix.app` (tesserix-cms, Payload).
  That CMS and `media.cms.tesserix.app` run on CloudFront in the platform
  account `916521377677`. **Unverified:** whether YES Hospital's content
  (pages, doctors, specialities, media) exists in this CMS or only in the old
  GKE Payload.
- Local clone: `/Users/mayu/Projects/tesserix-aws/yes-hospital`, checked out
  on branch `aws`, not `main`.

## Goals

1. A new member account, `clients`, in the org with the same guardrails as
   the others.
2. YES Hospital serving at `https://yes-hospital.tesserix.app` from the
   clients account, with its content from the shared CMS.
3. Nothing YES Hospital-related left in prod: no trust, no SSM parameter.
4. Client spend visible separately on the existing console Costs page,
   without new Cost Explorer calls.

## Non-goals (this design)

- Beauty & Cruor's move off GKE (next design).
- Moving co-parenting or Mothers Den (later designs).
- The console Billing page, kill switches and AI spend cap (their own design,
  once a client that uses AI moves; decisions are recorded below so they are
  not lost).
- Charging clients or invoicing.
- A Postgres in the clients account. No client in this slice needs a
  database.
- Helivanta's own accounts.
- Shipfold or any self-serve onboarding tool.

## Anti-goals

- A client deploy role that can touch prod, platform or development.
- Any client change that can affect the shared agent gateway or the shared
  CMS for other tenants.
- Changing how Tesserix's own products deploy.

## Decisions made by the owner

- **One shared clients account** for all client apps, including future
  websites for hospitals that use Helivanta. This is not one account per
  client.
- **Order:** YES Hospital first, then Beauty & Cruor. Co-parenting and Mothers
  Den follow later.
- **One CMS.** Clients stay tenants of the existing multi-tenant
  `tesserix-cms` in the platform account. A second, client-only CMS in the
  clients account was considered and not needed.
- **YES Hospital keeps `yes-hospital.tesserix.app`.**
- **Free over paid for protection:** client sites use the CloudFront Free
  flat-rate plan's WAF in place of a paid web ACL.
- **Onboarding is infrastructure-as-code per client now.** Shipfold (the
  self-serve deploy platform, still a prototype) is for later.
- Recorded for the later Billing design:
  - A new Platform → Billing page in `tesserix-home`, covering both client
    apps and Tesserix apps.
  - The existing Costs page stays as the report. Billing links to it and
    reuses its stored cost snapshots.
  - Kill switch actions: take offline, stop spend, cut AI, full freeze, and
    restore.
  - Only the owner and Samyak can use the switches. Production Tesserix apps
    also need type-to-confirm.
  - Each client has a monthly AI cap. Reaching it cuts that client's gateway
    key automatically, with a warning at 80%. This is the only automatic
    switch.
  - There is never a kill switch on the shared gateway.
  - Pricing later: a flat monthly fee plus AI usage.

## Design

### 1. The account (`org/`)

Add one entry to `accounts` in `org/terraform.tfvars`:

```hcl
clients = { email = "aws-clients@tesserix.app" } # apps Tesserix hosts for clients
```

SCPs and RCPs attach at the org root, so the new account gets the region
lock, deny-root and the us-east-1 Lambda@Edge rule with no further change.
`close_on_deletion = false` already protects it.

The mailbox `aws-clients@tesserix.app` must exist and receive mail before
apply. The address follows the pattern of the existing accounts; it is the
designer's call, and the owner can change it.

### 2. Inside the account

- **`accounts/main.tf`:**
  - Add the account ID to `local.account_ids`.
  - Add an `aws.clients` provider alias through
    `OrganizationAccountAccessRole`, using the same pattern as the other
    accounts.
  - Add `module "github_clients"` using `../modules/github-deploy`, with
    `repos = ["yes-hospital"]`, `environments = ["production"]`, and the
    existing yes-hospital subject prefix moved over from `github_prod`.
  - Add the new role to `deploy_role_arns`.
- **No VPC.** The OpenNext site runs as Lambda outside a VPC with CloudFront
  in front. Add `module "network_clients"` only when a client needs private
  networking (first likely: co-parenting's database).
- **Security baseline:** `security/clients/` copies `security/production/`
  (the `free-account-security` module: S3 public-access block and the Access
  Analyzer), with `allowed_account_ids` set to the new account.
- **Superseded 2027-01-01: Cloudflare proxy, not the Free plan.** AWS rejects
  sst.aws.Nextjs distributions for the Free (and Pro) plan: OpenNext's custom
  cache policy is a Business-tier feature ($200/month). The owner chose to
  proxy the host through Cloudflare's free plan instead (DDoS, managed rules,
  rate limit). A Cloudflare Transform Rule adds `x-origin-verify`; the
  CloudFront function returns 403 without it (SSM
  `/<app>/production/origin-verify`). The org region SCP now exempts
  `pricingplanmanager:*` in us-east-1, from the attempt. The original text
  follows for the record.
- **WAF: the CloudFront Free flat-rate plan, not a paid web ACL.** The owner
  asked for a free alternative to a ~$10/month pay-as-you-go ACL. Each client
  site's distribution subscribes to the CloudFront **Free** plan ($0/month).
  The plan includes:
  - its own WAF web ACL (up to 5 rules, including AWS Managed Rules)
  - IP rate limiting
  - always-on DDoS protection
  - 1M requests and 100 GB a month, with no overage charges; traffic over the
    allowance may be slowed, never billed

  Limits the builder must respect:
  - **3 Free plans per account.** That covers YES Hospital, Beauty & Cruor and
    one more. After that, a site uses Pro ($15/month) or pay-as-you-go.
  - The web ACL is per distribution and cannot be shared, so the SSM
    `/platform/waf/cloudfront-web-acl-arn` pattern from prod does not apply
    here.
  - Lambda@Edge is still billed pay-as-you-go. Shared rule groups, real-time
    logs and Shield Advanced are not allowed.
  - Accounts on the AWS Free Tier are not eligible. Confirm the new member
    account is on the paid plan.

  There is no `shared/clients/` stack. Subscription happens after the first
  deploy (step 7). If the plan turns out to be unavailable, stop and ask the
  owner. The fallbacks are a pay-as-you-go ACL copied from `shared/prod/waf.tf`
  (~$10/month), or no WAF with a reserved-concurrency cap on the server
  function.

### 3. Onboarding a client (the "module per client" decision)

In this slice, onboarding a client means adding its repo to `github_clients`.
A separate `modules/client` would be a wrapper around a single module, so it
is deferred. It is created when a second per-client resource appears (a
database login or a gateway key), and at that point it takes over
`github_clients`.

### 4. Cost visibility

Costs already groups by `LINKED_ACCOUNT` × `sst:app`, and the `sst:app` and
`sst:stage` tags are already active (`org/console-costs.tf`). Once the
account exists, YES Hospital appears on Costs as `clients` / `yes-hospital`.
No new tag is needed. Mapping apps to clients belongs to the later Billing
design.

The Costs page already discovers accounts through Organizations
`ListAccounts` (`tesserix-home/apps/console/lib/costs/aws.ts`), so the new
account appears with no console change.

### 5. YES Hospital move (in `tesserix/yes-hospital`)

Work from `main`, which holds the SST app and workflow. The local clone is on
branch `aws`, which differs from `main` only in dependency, Node and workflow
version bumps. It is not needed for this move.

1. `infra/aws/sst.config.ts`:
   - Set `ACCOUNT` to the clients account ID.
   - Set the local profile to `tesserix-clients`.
   - Remove the `$transform(sst.aws.Cdn, …webAclArn…)` block and its SSM read
     of `/platform/waf/cloudfront-web-acl-arn`. That parameter does not exist
     in the clients account.
   - Make the CDN ignore `webAclId` (Pulumi `ignoreChanges`), so redeploys do
     not detach the ACL the Free plan attaches. The builder finds the exact
     SST transform.
   - Update the header comment.
2. `infra/aws/README.md`: change the account ID, role ARN and the prod
   wording.
3. `.github/workflows/deploy-aws.yml`:
   - Add `CLOUDFLARE_DEFAULT_ACCOUNT_ID` to the job's `env`. This fixes the
     2026-12-18 failure.
   - Change the comments that name the prod account. The role itself comes
     from `vars.AWS_DEPLOY_ROLE_ARN`.
4. Add a local AWS CLI profile `tesserix-clients`, chained from
   `tesserix-mgmt` into `OrganizationAccountAccessRole` like the other member
   profiles. Also document it in this repo's README.

### 6. Content

Before cutover, check that tenant YES Hospital exists in `cms.tesserix.app`
with its pages and media. If it is missing, stop and ask the owner: the old
GKE Payload may or may not still be reachable to export from. Reference copies
of the live-site text are under `docs/reference/live-site-text/` in the
yes-hospital repo.

Set the `CMS_MEDIA_HOST` GitHub variable to `media.cms.tesserix.app`.

### 7. Cutover order

Steps that touch prod or DNS need the owner's go-ahead at the time.

1. Apply `org/` to create the account, and record its ID.
2. Apply `security/clients/`.
3. Apply `accounts/`:
   - `github_clients` trusts yes-hospital.
   - Remove yes-hospital from `github_prod`: drop it from the repo list and
     its subject prefix.
4. In the clients account, create SSM SecureString
   `/yes-hospital/production/cms-webhook-secret`. Use the **same value** the
   CMS sends as `x-cms-secret`, read it from the prod parameter, and do not
   print it.
5. In the yes-hospital repo's GitHub `production` environment, set
   `AWS_DEPLOY_ROLE_ARN` to the clients account's `github-deploy` role.
   `CLOUDFLARE_API_TOKEN` stays as it is.
6. Delete the stale Cloudflare record for `yes-hospital.tesserix.app`, the
   one pointing at GKE. The site is already down, so this costs no uptime.
   sst@4.17.2 cannot override an existing record.
7. Merge the yes-hospital changes to `main`. This deploys through the
   existing workflow, behind the environment's required reviewer. Then
   subscribe the new distribution to the CloudFront Free plan (console, or the
   PricingPlanManager API) and enable its managed rules and IP rate limit.
   Then redeploy once and confirm the ACL stays attached.
8. Verify:
   - `https://yes-hospital.tesserix.app` returns 200 through CloudFront.
   - The distribution shows the Free plan with a web ACL attached.
   - Pages render CMS content and images.
   - A CMS publish webhook reaches the site.
9. Delete the prod SSM parameter `/yes-hospital/production/cms-webhook-secret`.

## Verification

- `terraform plan` for `org/`, `accounts/` and `security/clients/` shows
  only the additions and removals above. In
  particular, `accounts/` must show no change to `github_prod`'s mark8ly trust
  or the other accounts.
- The existing `terraform test` suites in `modules/github-deploy/tests` and
  `org/tests` still pass.
- The clients deploy role cannot assume anything in other accounts. It trusts
  only `repo:tesserix@263674381/yes-hospital@1143152479:environment:production`.
- The yes-hospital CI and deploy workflow run green from `main`.

## Left to the builder

- Which managed rules fill the Free plan's 5 rules. Mirror prod's
  CloudFront ACL where it fits.
- Whether to subscribe to the plan through the console or the CLI/API, and
  how to record the subscription.
- Test coverage for the new stacks, following the `tests/` pattern the
  existing stacks use.

## Later designs, in order

1. Beauty & Cruor: from GKE (ArgoCD, GCS images, Cloudflare on
   `beautyandcruor.com`) to SST in the clients account.
2. The console Billing page, kill switches and AI cap.
3. Co-parenting out of `development`, with the first client Postgres and the
   `modules/client` extraction.
4. Mothers Den out of prod, including its admin CloudFront distribution
   `admin-mothersden.fe3dr.com`, and its gateway key moved to client billing.
5. Helivanta's own accounts.

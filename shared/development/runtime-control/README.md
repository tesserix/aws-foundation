# Product-owned development runtime controls

The owner requested independent GitHub start/stop workflows for Mark8ly,
Roamie and Helivanta, with a daily shutdown at 1 AM fixed AEST. Co-parenting
is excluded. No automatic morning start was requested.

Each product owns `.github/workflows/dev-sleep.yml`,
`infra/aws/dev-runtime.json`, its controller and tests. Identical small Node
controllers live in the independent product repositories so no product needs
cross-repository checkout permissions or a mutable remote script dependency.
Their manifests identify the exact current dev targets; synchronize controller
fixes across the three repositories when needed.

GitHub cron `0 15 * * *` requests shutdown at 1 AM AEST (UTC+10), which is
2 AM Melbourne time during AEDT. GitHub delivery may be delayed or dropped;
this is not an exact-time shutdown guarantee. Manual start/stop is available
per product. A repository variable `DEV_AUTO_SHUTDOWN=false` disables its
scheduled shutdown without disabling manual controls.

## Ownership and cost boundary

```mermaid
flowchart LR
  G[Product GitHub workflow] -->|OIDC: main-only environment| R[Product-scoped IAM role]
  R --> P[Own non-secret SSM recovery snapshot]
  R --> L[Own dev Lambda reservations]
  R --> E[Own dev ECS count and autoscaling]
```

No AWS scheduler, scheduled scaling action or shutdown Lambda is created.
Read-only discovery in Mumbai found no EventBridge Scheduler schedules,
EventBridge scheduled rules or ECS scheduled scaling actions to remove.
The equivalent us-east-1 inventory was denied by the existing organization SCP;
absence of schedules outside Mumbai was not verified.
The application's asynchronous helpers are not shutdown automation and remain
intact. No destructive AWS cleanup was performed.

Shared RDS, NAT, ALB, DNS, queues, buckets, Cognito, persistent databases and
backups remain running/retained. Their fixed costs continue. Sleeping only one
product cannot stop dependencies used by another product or Co-parenting.
Helivanta has no ECS service: throttling its four existing Lambdas suppresses
new invocations, while stopping its outbox defers durable publication. This
does not remove a large fixed idle charge because Lambda already bills on use.

## AWS resources

Account `737498657979`, region `ap-south-1`, SSO profile
`tesserix-development`. The backend key is
`shared/development/runtime-control.tfstate` in the existing shared state bucket.

This root owns exactly three `github-development-runtime-<product>` IAM roles
and their three inline policies. Each role trusts only its verified repository
OIDC subject in the `development-runtime` environment. Roamie and Helivanta use
GitHub's immutable repository-ID subject prefixes; Mark8ly uses its verified
default name-based subject. Every role limits writes to its own dev targets and
its own `/platform/development-runtime/<product>` standard SSM String. These
parameters contain names and capacity settings, never application credentials.

ECS service and scalable-target ARNs are exact allowlists. Lambda controls also
require the owning product and dev tags. No application-secret, RDS, networking,
resource-deletion, IAM administration or deployment permission is granted.

The three GitHub repositories have a separate `development-runtime` environment
with a custom main-branch-only policy and no required reviewers or secrets.
Existing development/production environments were not changed. This allows
scheduled jobs while preventing feature-branch OIDC use of these roles.

Recreate an environment with GitHub's environment PUT API using
`deployment_branch_policy: { protected_branches: false, custom_branch_policies: true }`,
then add a branch policy `{ name: "main", type: "branch" }`. AWS trust is not
changed by that GitHub configuration operation.

## Applied setup, 11 December 2026

After verifying the dev identity and reviewing the saved Terraform plan,
`terraform apply` created exactly six resources: three roles and three policies.
Nothing was replaced or deleted. This setup does not stop any product by itself.
The workflow files must reach each repository's default branch before nightly
schedules or manual dispatches become available.

Check the actual currently deployed configuration before changing a manifest:
cloud-generated function names can change on application deployment. A stop
captures current matching functions and preserves original settings on retries.
Start waits for ECS stability before restoring Lambda limits. Partial failures
retain a recovery checkpoint in SSM; rerun the same action after fixing the
reported dependency error. A deployment can wake or replace runtimes; stop again
if required. Update IAM and the product manifest together when a cluster or
scalable target is replaced. Production remains outside this control plane.

## Verification commands

Each product:

```sh
node --check infra/aws/scripts/dev-runtime.mjs
node --test infra/aws/scripts/dev-runtime.test.mjs
actionlint .github/workflows/dev-sleep.yml
git diff --check
```

Eleven controller tests pass per repository. They cover cross-account and
cross-product refusal, exact reservation restoration, repeated actions,
replacement/deleted functions, failed recovery-state persistence and resumable
partial stop/start. Tests failed before implementation and when exercising the
partial-state and replacement-function regressions, then passed after fixes.

This Terraform root:

```sh
terraform fmt -check -recursive
terraform validate
terraform test -filter=tests/safety.tftest.hcl
```

Six mocked plan tests pass, including Co-parenting exclusion, exact repository
trust, product resource/tag boundaries, no secret/shared-infrastructure actions
and refusal of the production account. `development-runtime-control.yml` runs
these checks on changes. A heterogeneous Terraform conditional failed the first
test run and was corrected before applying the reviewed create-only plan.

Read-only live `status` using the verified dev profile found eight Mark8ly
HTTP/image Lambdas and one Backend ECS service, one Roamie Lambda and its Media
and ReminderWorker services, and four Helivanta Lambdas with no ECS service.
Existing function limits were preserved; workloads were not stopped during
setup. IAM permission simulation must include `aws:RequestedRegion=ap-south-1`
to evaluate the existing organization region guard correctly.

Twenty-nine live IAM simulations allowed the roles' own Lambda, SSM and ECS
controls and denied production, Co-parenting, application-secret reads and shared
RDS stop operations. A refresh/plan from the current-main checkout reported no
changes after the six-resource apply. Workflow YAML passed `actionlint` in all
four repositories; controller syntax checks and `git diff --check` passed.

No hosted OIDC login or workflow stop/start has been claimed before publication.
After publication, dispatch `status` first to verify OIDC, then use the product's
workflow for the authorized runtime transition and review its summary.

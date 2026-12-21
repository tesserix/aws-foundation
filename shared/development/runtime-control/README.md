# Development runtime controls

## Roamie in the public foundation repository

Keep `tesserix/aws-foundation` public. The [workflow](../../../.github/workflows/roamie-dev-sleep.yml)
runs the controller and manifest in [roamie](roamie/) directly. It needs no
product checkout, PAT, dispatch token or product Actions minutes. Administrators
can still change visibility subject to organization policies.

Stop runs at 23:00 and 23:30 Australia/Melbourne. Delayed scheduled stops are
blocked from 07:00 until 23:00. Manual status, start and stop share one concurrency
group. There is no morning start. GitHub can drop runs or
[disable schedules after 60 inactive days](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule).
Check the first overnight run and recovery checkpoint. Re-enable disabled schedules
and use manual stop if needed.

### Cutover during Melbourne daylight

1. Publish the foundation workflow and controller together to protected main.
   Keep the old schedule available until cutover. Leave `ROAMIE_DEV_AGENT_GATEWAY`
   unset. Repository variable `ROAMIE_DEV_AUTO_SHUTDOWN=false` pauses only Roamie.
2. Review the Terraform plan for the Roamie trust change and one new ECS ARN.
   Apply through the foundation process. The previous product identity loses
   access at this point. Review all changes to OIDC-capable main workflows.
3. Run **Roamie development start / stop** with **status**. Verify the SSM
   checkpoint, Lambda reservation, Media and ReminderWorker. Retire the old
   product pipeline before its next trigger. Avoid overlapping product deployments
   because GitHub concurrency groups are repository-local.
4. Only after the private AgentGateway service exists at zero tasks without
   autoscaling, set `ROAMIE_DEV_AGENT_GATEWAY=true` here and verify status.
   Keep it enabled after the first three-service checkpoint.

Run from the foundation repository root.

```sh
actionlint .github/workflows/roamie-dev-sleep.yml
node --test shared/development/runtime-control/roamie/*.test.mjs
```

## Other products

Mark8ly, Helivanta and Home Chef retain product-local workflows under
`.github/workflows/dev-sleep.yml` and controllers in `infra/aws`.
Co-parenting, the blog and shared infrastructure remain outside shutdown.

GitHub cron `7 14-16 * * *` makes three attempts covering both Sydney UTC
offsets. The controller permits scheduled stops only between 1 AM and 7 AM
`Australia/Sydney`, including daylight saving, and skips delayed daytime runs.
GitHub can delay or drop every attempt: this remains best-effort scheduling.
Manual start/stop is available per product, with no automatic morning start.
`DEV_AUTO_SHUTDOWN=false` pauses scheduled stops. Home Chef controls only its
access Lambda and exact ECS service; it currently has no autoscaling target.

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

This root owns four IAM roles and four inline policies. Roamie trusts the
immutable foundation repository ID with the main branch ref. The other products
use their verified repository subjects in `development-runtime`. Every role limits writes to its own dev targets and
its own `/platform/development-runtime/<product>` standard SSM String. These
parameters contain names and capacity settings, never application credentials.

ECS service and scalable-target ARNs are exact allowlists. Lambda controls also
require the owning product and dev tags. No application-secret, RDS, networking,
resource-deletion, IAM administration or deployment permission is granted.

The other product repositories have a separate `development-runtime` environment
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

For product-local workflows:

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

## December 16 late-run correction

The December 16 Mark8ly scheduled run started at 07:19 UTC (18:19 Sydney),
well outside the intended sleep time. Development was subsequently started
again. The daytime guard is applied to all four controllers, with repeated
nightly attempts and explicit co-parenting/blog exclusions. Roamie's exact
scalable-target allowlist is updated to the current Media and ReminderWorker
targets. IAM remains limited to development account `737498657979`, Mumbai.

# aws-foundation

The AWS Organization for Tesserix products, built fresh in ap-south-1 (Mumbai).
Runs alongside the GKE cluster until each product has moved.

| Stack | What it holds | State |
|---|---|---|
| `bootstrap/` | S3 bucket for Terraform state | local (run once) |
| `org/` | Organization, member accounts, guardrail SCPs, org CloudTrail, budget, anomaly alerts | S3 |
| `accounts/` | Inside each member account: GitHub OIDC provider + `github-deploy` role | S3 |
| `shared/prod/` | Prod Postgres (foundation-owned) and the shared WAF web ACLs | S3 |
| `shared/agentgateway/` | Shared managed AI gateway, Vertex federation, scoped deployment identity and staged certificate/DNS automation | Separate S3 state per stack |

Accounts: `platform` (shared CMS and shared services), `prod`, `development`
(torn down and brought up on demand). Product runtimes remain in their owning
repositories: Mark8ly uses SST and Helivanta uses Terraform. This repository
owns shared foundations and delegated product DNS outside runtime teardown.

The [shared gateway runbook](shared/agentgateway/README.md) and
[R&D study](docs/rnd/agentgateway-aws-gcp-2026-12-12.md) describe the selected Sydney
AgentCore/Vertex design. Source and local checks do not establish production
deployment; the scoped SCP change and DNS cutover are disabled pending review.

## First-time setup

Manual, in the console, before any Terraform:

1. Sign up for the management account (company card, company email).
2. Turn on MFA for the root user, then stop using root.
3. Enable IAM Identity Center in ap-south-1 and create your admin user.
4. `aws configure sso` locally with that user.

Then:

```sh
cd bootstrap && terraform init && terraform apply
cd ../org
cp example.tfvars terraform.tfvars   # fill in real values
terraform init -backend-config="bucket=<state_bucket from bootstrap>"
terraform apply
cd ../accounts   # same init, then apply
```

## How this org was made

Signed up with AWS's "Sign up for AWS (new)" flow and then activated advanced features,
so AWS created the organization, Identity Center (us-east-1, Builder ID sign-in, no
permission sets) and some SCPs/RCPs. `org/` imports what it manages and leaves the rest.

- Day to day: `aws login --profile tesserix-mgmt` (Builder ID). Never the root user.
- Member accounts: CLI profiles `tesserix-prod`, `tesserix-platform`, `tesserix-development`
  chain from `tesserix-mgmt` into `OrganizationAccountAccessRole`.

## Deploying from GitHub

Each member account trusts GitHub jobs that run in a named environment:

| Account | Repo | GitHub environment |
|---|---|---|
| prod | mark8ly | `production` |
| development | mark8ly | `development` |
| platform | tesserix-cms | `production` |
| platform | tesserix-home | `dev`, `production` |

In the workflow: `permissions: id-token: write`, `environment: <name>`, then
`aws-actions/configure-aws-credentials` with `role-to-assume: arn:aws:iam::<id>:role/github-deploy`.
Give the `production` environment a required reviewer in GitHub.

## Moving a product off GKE

See [docs/migration](docs/migration/README.md): principles, inventory template, target patterns,
phases, cutover runbook and gotchas.


## Shared development database

Development products share one RDS Postgres instance while keeping separate
logical databases, roles and credentials. The [adoption procedure](shared/development/README.md)
records the exact existing Mark8ly survivor, metadata contract and source/state
handoff. New product deployments must consume that shared contract and must not
allocate another dev RDS. Physical DB/state ownership stays in this repository,
outside product teardown. The shared implementation uses Terraform; product
runtime tooling remains product-owned. Prepared adoption source is not evidence
that live handoff or database isolation acceptance has finished.

## Helivanta development DNS

The isolated [development DNS stack](products/helivanta/development/dns/README.md)
owns `dev.helivanta.app` and publishes product-specific zone/delegation metadata.
Its state is separate from shared Postgres and Helivanta runtime. Parent
Cloudflare delegation and application HTTPS need separate live verification.

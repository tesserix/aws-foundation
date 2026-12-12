# Gateway alignment with existing production — 12 December 2026

Follow-up requested by the owner: inspect how current production resources are
created and use the same foundation/operator conventions for the gateway.

## Observed production patterns

| Area | Source and live evidence | Gateway alignment |
| --- | --- | --- |
| Account | Production `838547582458`; management `329930151578`; platform `916521377677`; development `737498657979` | Same explicit account guards; gateway remains foundation-owned in the selected production account |
| Human deployment | `shared/prod/versions.tf` and `accounts/main.tf` assume production `OrganizationAccountAccessRole` from management; live trust names management and the member role has AdministratorAccess | Default provider chain is management → existing member role → scoped gateway deploy role. Backend keeps management source credentials |
| STS | Existing foundation uses Mumbai and the organization denies unrelated Sydney access | All role-assumption calls use Mumbai, while gateway service calls use Sydney. No general Sydney exemption is granted to the administrator role |
| State | `bootstrap/main.tf` creates `tesserix-tfstate-<management-account>` with versioning, encryption, locking and retention | Existing bucket, separate gateway state keys, expected owner `329930151578`; no second state bucket is created. Live bucket access still requires a valid management session |
| Product delivery | Live `github-deploy` trusts production environments for approved product repositories; product SST has stage/account guards | Product role and trusts are untouched. Optional gateway OIDC uses its own scoped role and protected production environment |
| OIDC subject | GitHub API reports immutable foundation prefix `repo:tesserix@263674381/aws-foundation@1487723365` | Corrected the preparatory role's name-only subject to the exact immutable production subject. No production environment currently exists, so OIDC deployment stays disabled |
| Shared contracts | Live Mumbai SSM publishes network metadata and `/platform/waf/cloudfront-web-acl-arn` | Runtime automatically reads the existing non-secret WAF contract using a Mumbai provider alias, rather than copying an ARN or creating another ACL |
| Tags | Live `prod-postgres` has `managed-by=terraform`, `stack=shared-prod`, `environment=production`, `product=shared`, `Name=prod-postgres`; Mark8ly SST uses its own `sst:*` tags | Terraform gateway resources retain the richer gateway tags and now also include `product=shared` and `Name`. No misleading SST tags are added to Terraform resources |
| VPCs | Live prod VPC is `vpc-025f1580efc00ec41`, with private subnet metadata in SSM | Existing VPCs keep authenticated HTTPS access. No duplicate VPC, blanket peering, new database or NAT is introduced. Optional PrivateLink remains explicitly same-region |
| GCP operator | Existing `scripts/co-parenting-terraform.py` uses `unidevidp@gmail.com`; explicit read-only calls verified project number `849928263410`, IAM owner membership and federation discovery | Added an explicit operator helper that obtains short-lived Google credentials only in the Terraform child environment; it does not switch global gcloud or ADC configuration |

The original GCP access blocker was specific to `admtesserix@gmail.com`; it is
not accurate to say no existing GCP operator has access. The newly verified
identity is selected explicitly. No secret value or OAuth token was printed,
written to an environment file or committed during discovery.

## Implementation and checks

- Added `deployment_auth_mode`: `foundation` is the normal management/member
  chain; `member` starts from the already assumed production foundation role;
  `direct` starts from the already assumed scoped gateway/OIDC role. Bootstrap
  does not accept `direct`.
- The scoped deploy role trusts the existing production member role by default.
  A separate new human principal is not a prerequisite. No management-root trust
  or blanket administrator grant was added to the gateway role.
- `scripts/agentgateway_operator.py` verifies the selected AWS source, removes
  stale ambient credentials/debug logging, keeps AWS credentials with the chosen
  profile, and supports the existing Google/Cloudflare operator sources without
  persisting credentials. Terraform's native role chain handles member access.
- The preflight verifies the same chain using temporary credentials held only in
  memory; it reports only boolean checks and non-secret account/region metadata.
- Regression checks first failed for the missing foundation role chain, implicit
  wrong Google identity, and name-only OIDC subject. After the fixes, nine
  Python checks and the affected Terraform suites passed. Terraform validation
  confirms the pinned provider accepts multiple ordered assume-role blocks.
- Unchanged model runtime tests were not repeated solely for documentation or
  authentication-tooling edits. Hosted Actions still has the previously verified
  account payment/spending-limit blocker; local checks are not presented as CI.

## Remaining execution boundary

The [updated preflight](agentgateway-production-preflight-2026-12-12.json) confirms
Google project/federation discovery now succeeds. The local
`tesserix-production` AWS profile is still ReadOnly, cannot assume
`OrganizationAccountAccessRole`, and is not an approved deployment source.
`tesserix-management-ops` and `tesserix-production-ops` return `No access`.
The documented console-login profile `tesserix-mgmt` is not currently configured.
Its successful login must be verified as management account `329930151578` before
using the existing foundation chain and state bucket.

No live IAM, SCP, network, database, certificate, DNS or gateway resource was
created or modified by these source changes. Sydney remains the owner's selected
reviewed exception; this task does not silently move the gateway back to Mumbai
or change unrelated production foundations. Capture and review actual production
plans and obtain the required named rollout/SCP/DNS approval before mutation.

The shared migration reference has historical SSM-secret guidance while the
applicable parent AGENTS.md says OpenBao-first. This change introduces no new
application secret store and preserves the explicitly retained Cloudflare source;
it does not use historical documentation to silently migrate secrets.

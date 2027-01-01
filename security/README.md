# Account security baseline

This foundation-owned stack adds account-wide S3 public-access blocking and an
ACCOUNT external Access Analyzer. Metered GuardDuty and automatic notifications
are disabled by default under the owner's 2026-12-13 cost instruction. Existing
notification infrastructure is retained, not deleted. It does not change application credentials,
rotate keys, migrate databases, delete resources, or grant runtime applications
new permissions.

| Stage | Account | Region | Root |
| --- | --- | --- | --- |
| Development | 737498657979 | ap-south-1 | development |
| Production | 838547582458 | ap-south-1 | production |
| Clients | pending (created at cutover) | ap-south-1 | clients |
| Platform (prepared; confirm rollout target) | 916521377677 | ap-south-1 | platform |

The existing organization definition lists these three member accounts. Management
329930151578 is separate. The owner authorized rollout on 2026-12-13; confirming the
third target and obtaining working deployment credentials remain operational gates.
The configured production/management Admin SSO profiles currently return “No access.”
Do not attempt to elevate or circumvent that authentication boundary.

## Controls and notification flow

All four S3 account public-access protections are enabled. Existing private
CloudFront OAC delivery remains supported. Resources protecting public access,
GuardDuty and Access Analyzer use Terraform prevent_destroy.

GuardDuty analysis is disabled by default (`enable_metered_monitoring = false`).
The owner explicitly approved disabling the new development detector on 2026-12-13.
If a separately approved paid rollout opts in, only base analysis is intended. S3 data-event, EKS audit/runtime, generic
runtime, EBS malware, RDS login and Lambda network protections are explicitly
DISABLED to prevent optional features being enabled by AWS defaults. This is an
intentional coverage/cost choice, not comprehensive detection of every workload.

```mermaid
flowchart LR
  G[GuardDuty severity >= 4] --> E[Account-scoped EventBridge rule]
  A[Active Access Analyzer finding] --> E
  E -->|metadata only| L[Private Lambda notifier]
  L --> S[SNS with AWS managed KMS encryption]
  S --> M[Confirmed monitored email recipients]
  L -->|delivery failure| Q[Encrypted failure queue, 14 days]
```

The Lambda has no function URL. Its resource permissions admit only the named
account's exact EventBridge rules. Its role can publish to only the security SNS
topic, write its own logs, send failures to its own queue, and use only the SNS
managed KMS key through SNS in this account. No general credential/data access is
granted. The topic requires TLS and does not grant public or cross-account publish.

EventBridge strips findings to account, region, event ID/time, finding ID and the
relevant type/severity/status fields before invoking Lambda. The notifier also
validates account/source/region, reconstructs its output from those metadata fields,
and returns sanitized dependency errors. Finding payloads, resources, descriptions,
user principals and network details are not forwarded or stored in the failure queue.
Execution has a 15-second deadline, concurrency two and bounded SDK/async retries.
Automatic finding rules are DISABLED in the default cost-conscious configuration.
The runtime also returns immediately when NOTIFICATIONS_ENABLED is not true, so
queued events cannot continue sending emails after the pause. No DynamoDB table
or scheduled email digest is provisioned. New deduplication/digest work was paused
before deployment to respect the no-additional-spend instruction.

Pass the owner-supplied monitored addresses using `TF_VAR_alert_recipients` (a JSON
array), not a committed variable file. The variable is sensitive. If metered notification delivery is separately approved and enabled, each recipient
must confirm its SNS subscription. Delivery is currently paused; findings remain
available in the Access Analyzer console. Publication success does not prove inbox delivery;
confirm every subscription and verify a clearly identified synthetic notification.

## Cost

The current default prevents GuardDuty analysis and automatic finding emails; S3
account blocking and standard external Access Analyzer have no added service fee.
This does not erase past AWS usage or guarantee an unchanged total account bill.
Retained idle resources have no new execution; previously written logs remain
subject to their existing retention and AWS billing allowances. No further paid
security service is authorized by the current owner instruction.


Official Mumbai price file, retrieved 2026-12-13 (published 2026-10-30):
https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonGuardDuty/current/ap-south-1/index.json

Base analysis is USD 0.0000044 per CloudTrail event (USD 4.40/million), plus USD 1.10
per GB for the first 500 GB/month of network/DNS analysis. For example, one million
events plus one GB per account would be USD 16.50/month across three accounts,
excluding taxes, free trials, messaging, KMS request, Lambda, queue, log and state
charges. This scenario is not measured account usage or a guaranteed forecast.
S3 public-access blocking and standard external Access Analyzer have no additional
service fee. No customer-managed KMS key or continuously running compute is added.

A USD 10/month GuardDuty budget **per account** emails all recipients at 80% actual
spend and 100% forecast spend. Budgets are delayed notifications, not a hard spending
cap, and do not automatically disable security monitoring. Review GuardDuty usage
statistics after activation and billing after trial expiry. Existing organization
cost controls remain unchanged.

## State, review and rollout

Development uses the established foundation development bucket and KMS key, with
a new `security/development/terraform.tfstate` key. Production and platform use
separate state keys; initialize them with the verified foundation state bucket.
Do not apply from scratch local state. Each provider has an exact account allowlist.

1. Verify STS identity/account and Mumbai region immediately before planning.
2. Inventory **all** buckets, including other products, for public policies and
   AllUsers/AuthenticatedUsers ACLs. The 2026-12-13 read-only inventory found no
   public policies or public ACLs across all 11 development and 8 production
   buckets. Platform is not yet inspected. This does not verify every consumer.
3. Recheck for existing GuardDuty detectors, Access Analyzers and same-named
   security resources. Import an existing control instead of creating a duplicate.
4. Run the affected checks, commit the exact source, and prepare a saved plan.
   Review resource addresses/actions privately; reject any deletion/replacement
   or unrelated product change. Plans/state contain recipient contact information.
5. Apply only the reviewed plan using an authorized deployment identity. Production
   rollout was requested by the owner; existing GitHub environment gates still apply.
6. Verify detector status, all optional features disabled, analyzer status, account
   S3 block, notifier/topic/failure queue IAM and recipient confirmations. Verify
   application/CDN health and metadata-only test delivery; inspect failed invocation
   metrics and the failure queue. Do not mark monitoring operational with pending
   email subscriptions or an untested target.

This is a Mumbai baseline. It does not assert coverage of every AWS region, root
MFA or identity-provider MFA. Identity Center and centrally removed root credentials
must be checked by their authorized organization administrator. Application-specific
IAM/SSM credential-writer isolation and the older Mark8ly redirect bucket's missing
bucket-level block remain owned by the Mark8ly security release.

## Checks

```sh
node --test modules/account-security/tests/*.test.mjs
terraform -chdir=modules/account-security init -backend=false -input=false -lockfile=readonly
terraform -chdir=modules/account-security validate
terraform -chdir=modules/account-security test
terraform fmt -check -recursive modules/account-security security
# Repeat init -backend=false and validate for security/{development,production,platform}.
```

Eight legacy-monitoring safety cases and one shared-free-policy case use a mocked AWS provider, including one mocked
apply to resolve computed ARNs. No test accesses AWS or claims deployed acceptance. The added default-off test
protects the cost constraint; the runtime pause test prevents queued email spam.
Four notification tests and three repository policy guards cover safe metadata delivery, foreign-origin rejection and sanitized
failure behavior. CI runs these checks without AWS credentials or write permissions.

## Development cost rollback and notification pause

The first development apply created the free controls, detector and notification
resources but SNS rejected its topic policy because its two statements lacked unique Sid fields. No resource was
deleted. This fix assigns unique statement IDs and uses narrowly enumerated supported actions.
The owner then expressly approved: "disable the new development GuardDuty
detector; keep free controls". The saved rollback plan must contain no deletions,
retain the S3 block/analyzer and disable the detector plus finding-email rules.

The first Access Analyzer scan surfaced 15 active findings: seven public Lambda
endpoints and eight IAM trusts. Finding bb7a9e8c-6ba1-4358-8ca6-1ba39c0157ea is the
OrganizationAccountAccessRole trust to management 329930151578, isPublic=false.
These are permission findings, not proof of intrusion. Public application origins
still require application-specific guard verification. No finding was archived or
automatically declared harmless to reduce email volume.

## One shared free policy for every member account

`modules/free-account-security` is the sole owner of the S3 public-access block
and standard ACCOUNT external analyzer. Production and platform call it directly
and therefore cannot create GuardDuty, email subscriptions, budgets, Lambda or
DynamoDB resources. Development calls it through the existing account-security
wrapper, retaining the already-created monitoring resources in a disabled state.
Two Terraform moved blocks preserve the existing development S3/analyzer resources
while consolidating their configuration; they do not replace or delete anything.
The cost-control test prevents paid resources/hidden modules in the free policy.
Account allowlists are checked against `accounts/main.tf`.

All three **configured member accounts** use the same free policy in source. Only
development has been applied. Production/platform must not be reported as deployed
until the corresponding write identity and target have been verified and the
free-only plan applied. The separate organization management account is not silently
added as an application-account target.

## Reproducible developer and hosted-CI provider verification

The initial Linux CI run found that macOS-only `h1` package hashes did not validate
Linux's unpacked cached providers under a read-only lock. Generate authenticated
package hashes for both platforms; do not disable checksum verification or the
read-only lockfile check:

```sh
terraform -chdir=STACK providers lock -platform=darwin_arm64 -platform=linux_amd64
```

Apply this to both security modules and all three roots whenever their provider
requirements change. Package versions remain pinned; the extra hashes are retrieved
from HashiCorp-signed releases. The repository policy guard requires additional
platform hashes so this failure is caught before publishing.

The owner authorized temporary public visibility for foundation CI, followed by
restoring the repository to private. That does not retract copies made while public.
During any public window, require approval for all external fork contributors before
enabling Actions. Mark8ly is already public and uses that stricter approval policy.
No billing/spending limit is increased by this procedure.

# Optional private consumer access

Use this module in the owning consumer account only for an approved Sydney VPC.
Pass its provider, account ID, environment, exact production gateway ARN, two
subnets and the security groups of authorized workloads. It creates a tagged
interface endpoint and TLS-only security-group rules. JWT authorization remains
required. No VPC peering, cross-account role trust or database access is granted.

Existing Mumbai consumers use the authenticated public endpoint over their
existing egress; no network change is required. Same-region PrivateLink is an
optional paid privacy path and has not been deployed or runtime verified.
Its private DNS applies to AWS's gateway hostname, not the CloudFront hostname.
See the [operator runbook](../../shared/agentgateway/README.md).

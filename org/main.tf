# The AWS Organization, its member accounts and the guardrails on them.
# Applied from the management account.
#
# The org was created by AWS's "Sign up for AWS (new)" flow and then switched to
# advanced features, so several pieces already existed and are imported, not created:
# the organization, AWS's region-restriction SCP, its ManagedAccountSecurityControlPolicy
# SCP and its ManagedAccountResourceControlPolicy RCP (the last two are left as AWS made them).
# Sign-in is IAM Identity Center in us-east-1 with AWS Builder ID as the identity source,
# delegated to the "Tesserix Identity Delegated Admin" account; this stack does not manage it.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
  backend "s3" {
    # bucket comes from bootstrap output: terraform init -backend-config="bucket=<state_bucket>"
    key          = "org/terraform.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
  default_tags { tags = { managed-by = "terraform", stack = "org" } }
}

data "aws_caller_identity" "me" {}

import {
  to = aws_organizations_organization.this
  id = var.organization_id
}

resource "aws_organizations_organization" "this" {
  feature_set = "ALL"

  # Both must stay listed: dropping one here would switch it off org-wide.
  enabled_policy_types = ["SERVICE_CONTROL_POLICY", "RESOURCE_CONTROL_POLICY"]

  # Everything AWS enabled at signup (account access manager, Builder ID sign-in,
  # cost tools) plus CloudTrail for the org trail. Removing any of these disables it.
  aws_service_access_principals = [
    "account-access.amazonaws.com",
    "account.amazonaws.com",
    "cloudtrail.amazonaws.com",
    "compute-optimizer.amazonaws.com",
    "cost-optimization-hub.bcm.amazonaws.com",
    "iam.amazonaws.com",
    "notifications.amazonaws.com",
    "sso.amazonaws.com",
  ]
}

resource "aws_organizations_account" "member" {
  for_each = var.accounts

  name              = each.key
  email             = each.value.email
  close_on_deletion = false # removing it from this file must never close a live account

  lifecycle { ignore_changes = [role_name] }
}

# --- Guardrails on every member account (SCPs never apply to the management account) ---

# AWS's own region lock, adopted so we can edit it. Only change from AWS's version:
# RegionFloor allows ap-south-1 (Mumbai) instead of ap-southeast-2 (Sydney).
# The us-east-1 / us-west-2 statements exempt global services and are AWS's lists.
import {
  to = aws_organizations_policy.region_restriction
  id = var.region_policy_id
}

resource "aws_organizations_policy" "region_restriction" {
  name        = "AdvancedModeRegionRestrictionSecurityControlPolicy"
  description = "AdvancedModeRegionRestrictionSecurityControlPolicy"
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode(local.active_region_policy)
  depends_on  = [aws_organizations_policy_attachment.agentgateway_sydney]
}

# Lambda@Edge functions can only be created in us-east-1, so the region lock above exempts
# lambda:* there. This keeps that exemption to edge functions: in us-east-1, Lambda may only touch
# functions whose name contains "EdgeFn", the name SST gives a CloudFront-signing edge function
# (`<app>-<stage>-<Site>EdgeFn-<suffix>`, versions included). A separate policy rather than a
# statement in region-restriction.json, which is near the SCP size limit.
resource "aws_organizations_policy" "edge_lambda_only" {
  name        = "us-east-1-lambda-edge-only"
  description = "In us-east-1, Lambda is allowed only for Lambda@Edge functions named *EdgeFn*"
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid         = "DenyNonEdgeLambdaInUsEast1"
      Effect      = "Deny"
      Action      = "lambda:*"
      NotResource = ["arn:aws:lambda:us-east-1:*:function:*EdgeFn*"]
      Condition   = { StringEquals = { "aws:RequestedRegion" = "us-east-1" } }
    }]
  })
}

resource "aws_organizations_policy_attachment" "edge_lambda_only" {
  policy_id = aws_organizations_policy.edge_lambda_only.id
  target_id = aws_organizations_organization.this.roots[0].id
}

# Member accounts we create have a root user; nobody should ever use it.
resource "aws_organizations_policy" "deny_root" {
  name = "deny-root-user"
  type = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyRootUser"
      Effect    = "Deny"
      Action    = "*"
      Resource  = "*"
      Condition = { StringLike = { "aws:PrincipalArn" = "arn:aws:iam::*:root" } }
    }]
  })
}

resource "aws_organizations_policy_attachment" "deny_root" {
  policy_id = aws_organizations_policy.deny_root.id
  target_id = aws_organizations_organization.this.roots[0].id
}

output "management_account_id" {
  value = data.aws_caller_identity.me.account_id
}

output "account_ids" {
  value = { for k, a in aws_organizations_account.member : k => a.id }
}

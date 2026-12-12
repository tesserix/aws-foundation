variable "enable_agentgateway_sydney" {
  description = "REVIEW FLAG: apply only after named organization-policy approval. Admits Sydney gateway services for four exact production roles; does not open Sydney organization-wide."
  type        = bool
  default     = false
}

locals {
  original_region_policy = jsondecode(file("${path.module}/policies/region-restriction.json"))
  original_region_floor  = one([for s in local.original_region_policy.Statement : s if s.Sid == "RegionFloor"])
  gateway_sydney_roles = [
    "arn:aws:iam::838547582458:role/agentgateway-production-deploy",
    "arn:aws:iam::838547582458:role/agentgateway-production-runtime",
    "arn:aws:iam::838547582458:role/agentgateway-production-control",
    "arn:aws:iam::838547582458:role/agentgateway-production-vertex",
  ]
  gateway_sydney_services = [
    "bedrock-agentcore:*", "bedrock:*", "bedrock-mantle:*",
    "lambda:*", "logs:*", "cloudwatch:*", "cloudformation:*", "ssm:*",
    "ec2:Describe*", "sts:GetCallerIdentity",
  ]
  # Split instead of exceeding the SCP's 5,120-character limit. The extra
  # restrictive policy must be attached before RegionFloor leaves the old SCP.
  gateway_region_policy = {
    Version = "2012-10-17"
    Statement = [
      merge(local.original_region_floor, {
        Condition = {
          StringNotEquals = { "aws:RequestedRegion" = concat(local.original_region_floor.Condition.StringNotEquals["aws:RequestedRegion"], ["ap-southeast-2"]) }
        }
      }),
      {
        Sid = "SydneyGatewayPrincipals", Effect = "Deny", NotAction = local.original_region_floor.NotAction, Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestedRegion" = "ap-southeast-2" }
          ArnNotEquals = { "aws:PrincipalArn" = local.gateway_sydney_roles }
        }
      },
      {
        Sid = "SydneyGatewayServices", Effect = "Deny", NotAction = distinct(concat(local.original_region_floor.NotAction, local.gateway_sydney_services)), Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestedRegion" = "ap-southeast-2" }
          ArnEquals    = { "aws:PrincipalArn" = local.gateway_sydney_roles }
        }
      }
    ]
  }
  active_region_policy = {
    Version   = "2012-10-17"
    Statement = [for s in local.original_region_policy.Statement : s if !var.enable_agentgateway_sydney || s.Sid != "RegionFloor"]
  }
}

resource "aws_organizations_policy" "agentgateway_sydney" {
  count       = var.enable_agentgateway_sydney ? 1 : 0
  name        = "agentgateway-scoped-sydney-region-floor"
  description = "Preserve regional restrictions; admit only dedicated production gateway roles and services in Sydney"
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode(local.gateway_region_policy)
  lifecycle {
    precondition {
      condition     = length(jsonencode(local.gateway_region_policy)) <= 5120 && length(jsonencode(local.active_region_policy)) <= 5120
      error_message = "Both region SCPs must fit the AWS 5,120-character limit."
    }
  }
}

resource "aws_organizations_policy_attachment" "agentgateway_sydney" {
  count     = var.enable_agentgateway_sydney ? 1 : 0
  policy_id = aws_organizations_policy.agentgateway_sydney[0].id
  target_id = aws_organizations_organization.this.roots[0].id
}

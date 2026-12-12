terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers { aws = { source = "hashicorp/aws", version = "= 6.75.0" } }
  backend "s3" {
    expected_bucket_owner = "329930151578"
    allowed_account_ids   = ["329930151578", "838547582458"]
    key                   = "shared/agentgateway/bootstrap.tfstate"
    region                = "ap-south-1"
    use_lockfile          = true
    encrypt               = true
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["838547582458"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = var.deployment_auth_mode == "foundation" ? ["arn:aws:iam::838547582458:role/OrganizationAccountAccessRole"] : []
    content { role_arn = assume_role.value }
  }
  default_tags {
    tags = {
      managed-by  = "terraform", repository = "tesserix/aws-foundation", service = "agentgateway", owner = "platform"
      environment = "production", cost-centre = "shared-ai", data-classification = "restricted", criticality = "tier-1"
      product     = "shared", Name = "agentgateway-production"
    }
  }
}

variable "deployment_principal_arns" {
  description = "Exact approved IAM roles allowed to assume the gateway deployment role. Never an account root or a wildcard."
  type        = set(string)
  default     = ["arn:aws:iam::838547582458:role/OrganizationAccountAccessRole"]
  validation {
    condition     = alltrue([for arn in var.deployment_principal_arns : can(regex("^arn:aws:iam::[0-9]{12}:role/[^*]+$", arn)) && !strcontains(arn, "ReadOnly")])
    error_message = "Use exact approved write-capable IAM role ARNs, without wildcard or root trust."
  }
}

variable "enable_github_deployment" {
  description = "Trust only this repository's protected production environment using the pre-existing GitHub OIDC provider. Use the repository delivery workflow after this trust and state access are approved and bootstrapped."
  type        = bool
  default     = false
}

variable "state_bucket_arn" {
  description = "Existing foundation state bucket ARN. Its owner must separately permit this role; this stack does not broaden the bucket policy."
  type        = string
  default     = "arn:aws:s3:::tesserix-tfstate-329930151578"
  validation {
    condition     = can(regex("^arn:aws:s3:::[a-z0-9.-]+$", var.state_bucket_arn))
    error_message = "Specify one exact existing state bucket."
  }
}

locals {
  account = "838547582458"
  roles   = [for suffix in ["runtime", "control", "vertex"] : "arn:aws:iam::${local.account}:role/agentgateway-production-${suffix}"]
}

resource "aws_iam_policy" "boundary" {
  name = "agentgateway-production-workloads"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream", "bedrock:InvokeGuardrailChecks", "bedrock-mantle:CreateInference", "bedrock-mantle:GetInference", "bedrock-mantle:ListModels", "bedrock-mantle:GetModel", "bedrock:ListFoundationModels", "bedrock:GetFoundationModel", "bedrock:GetFoundationModelAvailability", "bedrock-agentcore:CreatePolicy", "bedrock-agentcore:UpdatePolicy", "bedrock-agentcore:GetPolicy", "bedrock-agentcore:DeletePolicy", "bedrock-agentcore:CreateGatewayRateLimit", "bedrock-agentcore:UpdateGatewayRateLimit", "bedrock-agentcore:GetGatewayRateLimit", "bedrock-agentcore:DeleteGatewayRateLimit", "bedrock-agentcore:CreateGatewayRule", "bedrock-agentcore:UpdateGatewayRule", "bedrock-agentcore:DeleteGatewayRule", "bedrock-agentcore:InvokeGateway", "bedrock-agentcore:AuthorizeAction", "bedrock-agentcore:PartiallyAuthorizeActions", "bedrock-agentcore:GetPolicyEngine", "sts:GetCallerIdentity", "lambda:InvokeFunction", "lambda:InvokeFunctionUrl", "logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "*"
      Condition = { StringEquals = { "aws:RequestedRegion" = "ap-southeast-2" } }
    }]
  })
}

resource "aws_iam_role" "deploy" {
  name = "agentgateway-production-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      length(var.deployment_principal_arns) == 0 ? [] : [{
        Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = sort(tolist(var.deployment_principal_arns)) }
      }],
      var.enable_github_deployment ? [{
        Effect    = "Allow", Action = "sts:AssumeRoleWithWebIdentity"
        Principal = { Federated = "arn:aws:iam::${local.account}:oidc-provider/token.actions.githubusercontent.com" }
        Condition = { StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:tesserix@263674381/aws-foundation@1487723365:environment:production"
        } }
      }] : []
    )
  })
  lifecycle {
    precondition {
      condition     = length(var.deployment_principal_arns) > 0 || var.enable_github_deployment
      error_message = "Provision an explicitly approved deploy principal or protected GitHub production environment."
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  role = aws_iam_role.deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CreateOnlyBoundedGatewayRoles", Effect = "Allow", Action = ["iam:CreateRole", "iam:PutRolePermissionsBoundary"], Resource = local.roles
        Condition = { StringEquals = { "iam:PermissionsBoundary" = aws_iam_policy.boundary.arn } }
      },
      {
        Sid      = "ManageOnlyGatewayRoles", Effect = "Allow"
        Action   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:UpdateAssumeRolePolicy", "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:TagRole", "iam:UntagRole", "iam:DeleteRole"]
        Resource = local.roles
      },
      {
        Sid       = "PassOnlyBoundedWorkloads", Effect = "Allow", Action = "iam:PassRole", Resource = local.roles
        Condition = { StringEquals = { "iam:PassedToService" = ["lambda.amazonaws.com", "bedrock-agentcore.amazonaws.com"] } }
      },
      {
        Sid       = "ManagedGatewayResources", Effect = "Allow", Action = "bedrock-agentcore:*"
        Resource  = ["arn:aws:bedrock-agentcore:ap-southeast-2:${local.account}:gateway/agentgateway-production*", "arn:aws:bedrock-agentcore:ap-southeast-2:${local.account}:policy-engine/agentgateway_production*"]
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-southeast-2" } }
      },
      {
        Sid      = "InspectGatewayCatalog", Effect = "Allow"
        Action   = ["bedrock-agentcore:ListGateways", "bedrock-agentcore:ListPolicyEngines", "bedrock:ListFoundationModels", "bedrock:GetFoundationModelAvailability", "bedrock:ListInferenceProfiles", "bedrock:GetInferenceProfile"]
        Resource = "*", Condition = { StringEquals = { "aws:RequestedRegion" = "ap-southeast-2" } }
      },
      {
        Sid      = "GatewayRuntimeAndConfiguration", Effect = "Allow"
        Action   = ["lambda:*", "logs:*", "cloudformation:*", "ssm:PutParameter", "ssm:GetParameter", "ssm:DeleteParameter", "ssm:AddTagsToResource", "ssm:RemoveTagsFromResource", "ssm:ListTagsForResource"]
        Resource = ["arn:aws:lambda:ap-southeast-2:${local.account}:function:agentgateway-production-*", "arn:aws:logs:ap-southeast-2:${local.account}:log-group:/aws/lambda/agentgateway-production-*", "arn:aws:cloudformation:ap-southeast-2:${local.account}:stack/agentgateway-production-*/*", "arn:aws:ssm:ap-southeast-2:${local.account}:parameter/platform/agentgateway/production/*"]
      },
      {
        Sid = "StateReadWrite", Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject"], Resource = "${var.state_bucket_arn}/shared/agentgateway/*"
      },
      {
        Sid = "ReadSharedProductionContract", Effect = "Allow", Action = "ssm:GetParameter", Resource = "arn:aws:ssm:ap-south-1:${local.account}:parameter/platform/waf/cloudfront-web-acl-arn"
      },
      {
        Sid = "StateLocksOnly", Effect = "Allow", Action = "s3:DeleteObject", Resource = "${var.state_bucket_arn}/shared/agentgateway/*.tflock"
      },
      {
        Sid       = "StateList", Effect = "Allow", Action = "s3:ListBucket", Resource = var.state_bucket_arn
        Condition = { StringLike = { "s3:prefix" = ["shared/agentgateway/*"] } }
      },
      {
        Sid       = "CreateTaggedGatewayEdge", Effect = "Allow", Action = ["cloudfront:CreateDistribution", "cloudfront:CreateDistributionWithTags", "cloudfront:TagResource"], Resource = "*"
        Condition = { StringEquals = { "aws:RequestTag/service" = "agentgateway", "aws:RequestTag/environment" = "production" } }
      },
      {
        Sid       = "ManageTaggedGatewayEdge", Effect = "Allow", Action = ["cloudfront:GetDistribution", "cloudfront:GetDistributionConfig", "cloudfront:UpdateDistribution", "cloudfront:DeleteDistribution", "cloudfront:ListTagsForResource", "cloudfront:TagResource", "cloudfront:UntagResource"], Resource = "arn:aws:cloudfront::${local.account}:distribution/*"
        Condition = { StringEquals = { "aws:ResourceTag/service" = "agentgateway" } }
      },
      {
        Sid = "InspectEdgeDependencies", Effect = "Allow", Action = ["acm:DescribeCertificate", "wafv2:GetWebACL", "cloudfront:GetCachePolicy", "cloudfront:GetOriginRequestPolicy", "cloudfront:GetResponseHeadersPolicy"], Resource = "*"
      },
      {
        Sid      = "GatewayMonitoring", Effect = "Allow"
        Action   = ["cloudwatch:PutMetricAlarm", "cloudwatch:DescribeAlarms", "cloudwatch:DeleteAlarms", "cloudwatch:TagResource", "cloudwatch:UntagResource", "cloudwatch:ListTagsForResource", "cloudwatch:PutDashboard", "cloudwatch:GetDashboard", "cloudwatch:DeleteDashboards"]
        Resource = ["arn:aws:cloudwatch:ap-southeast-2:${local.account}:alarm:agentgateway-production-*", "arn:aws:cloudwatch::${local.account}:dashboard/agentgateway-production"]
      },
      {
        Sid       = "CreateTaggedGatewayCertificate", Effect = "Allow", Action = "acm:RequestCertificate", Resource = "*"
        Condition = { StringEquals = { "aws:RequestTag/service" = "agentgateway" } }
      },
      {
        Sid       = "MaintainGatewayCertificate", Effect = "Allow", Action = ["acm:AddTagsToCertificate", "acm:RemoveTagsFromCertificate", "acm:ListTagsForCertificate", "acm:DeleteCertificate"], Resource = "arn:aws:acm:us-east-1:${local.account}:certificate/*"
        Condition = { StringEquals = { "aws:ResourceTag/service" = "agentgateway" } }
      }
    ]
  })
}

output "deployment_role_arn" { value = aws_iam_role.deploy.arn }
output "workload_boundary_arn" { value = aws_iam_policy.boundary.arn }

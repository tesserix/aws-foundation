terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers { aws = { source = "hashicorp/aws", version = "= 6.75.0" } }
  backend "s3" {
    bucket                = "tesserix-agent-state-916521377677"
    key                   = "shared/agentgateway/adapter-delivery.tfstate"
    region                = "ap-south-1"
    expected_bucket_owner = "916521377677"
    allowed_account_ids   = ["916521377677"]
    use_lockfile          = true
    encrypt               = true
  }
}
provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["916521377677"]
}
locals {
  account = "916521377677"
  service = "arn:aws:ecs:ap-south-1:${local.account}:service/agentgateway-mumbai/agentgateway-mumbai"
  ecr     = "arn:aws:ecr:ap-south-1:${local.account}:repository/agentgateway-adapter"
  base = [
    { Effect = "Allow", Action = ["ecs:DescribeServices"], Resource = local.service },
    { Effect = "Allow", Action = ["ecs:DescribeTaskDefinition"], Resource = "*" },
    { Effect = "Allow", Action = ["ecr:DescribeImages", "ecr:DescribeImageScanFindings"], Resource = local.ecr },
  ]
  publish = [
    { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
    { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage"], Resource = local.ecr },
  ]
  deploy = [
    { Effect = "Allow", Action = ["ecs:UpdateService"], Resource = local.service },
    { Effect = "Allow", Action = ["ecs:RegisterTaskDefinition"], Resource = "arn:aws:ecs:ap-south-1:${local.account}:task-definition/agentgateway-mumbai:*" },
    {
      Effect    = "Allow"
      Action    = ["iam:PassRole"]
      Resource  = [for role in ["agentgateway-platform-vertex", "agentgateway-platform-ecs-execution"] : "arn:aws:iam::${local.account}:role/${role}"]
      Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
    }
  ]
}
resource "aws_iam_role" "delivery" {
  for_each = toset(["production-plan", "production"])
  name     = "agentgateway-adapter-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = "arn:aws:iam::${local.account}:oidc-provider/token.actions.githubusercontent.com" }
      Condition = { StringEquals = {
        "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        "token.actions.githubusercontent.com:sub" = "repo:tesserix@263674381/aws-foundation@1487723365:environment:${each.key}"
      } }
    }]
  })
}
resource "aws_iam_role_policy" "delivery" {
  for_each = aws_iam_role.delivery
  name     = "adapter-only"
  role     = each.value.name
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.base, [for rule in local.publish : rule if each.key == "production-plan"], [for rule in local.deploy : rule if each.key == "production"])
  })
}

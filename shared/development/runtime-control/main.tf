terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "shared/development/runtime-control.tfstate"
    region              = "ap-south-1"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["737498657979"]
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["737498657979"]
  default_tags {
    tags = { managed-by = "terraform", environment = "development", component = "github-runtime-control" }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "Runtime controls belong only to the development account."
    }
  }
}

locals {
  products = {
    mark8ly = {
      subject  = "repo:tesserix/mark8ly:environment:development-runtime"
      services = ["arn:aws:ecs:ap-south-1:737498657979:service/mark8ly-development-ClusterCluster-hetksbrd/Backend"]
      scaling  = ["arn:aws:application-autoscaling:ap-south-1:737498657979:scalable-target/0ec50d83cf8bede64d748daa142987089155"]
    }
    roamie = {
      subject  = "repo:tesserix@263674381/roamie@1387237581:environment:development-runtime"
      services = ["arn:aws:ecs:ap-south-1:737498657979:service/roamie-development-ClusterCluster-cdnsmxwn/Media", "arn:aws:ecs:ap-south-1:737498657979:service/roamie-development-ClusterCluster-cdnsmxwn/ReminderWorker"]
      scaling  = ["arn:aws:application-autoscaling:ap-south-1:737498657979:scalable-target/0ec540f3670b584b4141a21664d7750f2e82", "arn:aws:application-autoscaling:ap-south-1:737498657979:scalable-target/0ec5c0cdf7e71ddb45cb92ae4c9cbb92fdc9"]
    }
    homechef = {
      subject  = "repo:tesserix/Home-Chef-App:environment:development-runtime"
      services = ["arn:aws:ecs:ap-south-1:737498657979:service/homechef-development/homechef-development"]
      scaling  = []
    }
    helivanta = {
      subject  = "repo:tesserix@263674381/helivanta@1305713243:environment:development-runtime"
      services = []
      scaling  = []
    }
  }
}

resource "aws_iam_role" "runtime" {
  for_each             = local.products
  name                 = "github-development-runtime-${each.key}"
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = "arn:aws:iam::737498657979:oidc-provider/token.actions.githubusercontent.com" }
      Condition = { StringEquals = {
        "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        "token.actions.githubusercontent.com:sub" = each.value.subject
      } }
    }]
  })
}

resource "aws_iam_role_policy" "runtime" {
  for_each = local.products
  name     = "own-development-runtime"
  role     = aws_iam_role.runtime[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "OwnRecoveryState", Effect = "Allow", Action = ["ssm:GetParameter", "ssm:PutParameter"]
        Resource = "arn:aws:ssm:ap-south-1:737498657979:parameter/platform/development-runtime/${each.key}"
      },
      {
        Sid = "LambdaInventory", Effect = "Allow", Action = ["lambda:ListFunctions"], Resource = "*"
      },
      {
        Sid      = "OwnLambdaTags", Effect = "Allow", Action = ["lambda:ListTags"]
        Resource = "arn:aws:lambda:ap-south-1:737498657979:function:${each.key}-development-*"
      },
      {
        Sid      = "OwnSstLambdas", Effect = "Allow"
        Action   = ["lambda:GetFunctionConcurrency", "lambda:PutFunctionConcurrency", "lambda:DeleteFunctionConcurrency"]
        Resource = "arn:aws:lambda:ap-south-1:737498657979:function:${each.key}-development-*"
        Condition = { StringEquals = {
          "aws:ResourceTag/sst:app" = each.key, "aws:ResourceTag/sst:stage" = "development"
        } }
      },
      {
        Sid      = "OwnTerraformLambdas", Effect = "Allow"
        Action   = ["lambda:GetFunctionConcurrency", "lambda:PutFunctionConcurrency", "lambda:DeleteFunctionConcurrency"]
        Resource = "arn:aws:lambda:ap-south-1:737498657979:function:${each.key}-development-*"
        Condition = { StringEquals = {
          "aws:ResourceTag/product" = each.key, "aws:ResourceTag/environment" = "development"
        } }
      }
      ], [for statement in [
        {
          Sid      = "OwnEcsServices", Effect = "Allow", Action = ["ecs:DescribeServices", "ecs:UpdateService"]
          Resource = each.value.services
        },
        {
          Sid = "ScalingInventory", Effect = "Allow", Action = ["application-autoscaling:DescribeScalableTargets"], Resource = "*"
        },
        {
          Sid      = "OwnEcsScaling", Effect = "Allow", Action = ["application-autoscaling:RegisterScalableTarget"]
          Resource = each.value.scaling
        }
    ] : statement if length(each.value.services) > 0 && length(statement.Resource) > 0])
  })
}

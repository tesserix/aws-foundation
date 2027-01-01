# The Billing page's switches in the clients account (tesserix-home
# docs/superpowers/plans/2027-01-01-billing-kill-switches-3.md). Assumed by the
# console server role, as org/console-costs.tf's cost reader is.

variable "offline_kv_store_arns" {
  description = "CloudFront KeyValueStores the console may flip an app's tesserix:offline key in. One per client SST site that has the offline check."
  type        = list(string)
  # yes-hospital-production-SiteKvStore (SST creates it with the site).
  default = ["arn:aws:cloudfront::326820228159:key-value-store/23f9aeef-dabf-4539-91f9-eb3d9344cfc4"]
}

variable "stop_spend_apps" {
  description = "sst:app tags whose Lambda functions the console may set to reserved concurrency 0 (Stop spend) and restore."
  type        = list(string)
  default     = ["yes-hospital"]
}

resource "aws_iam_role" "console_switch" {
  name = "tesserix-console-switch"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::916521377677:root" }
      Condition = {
        ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::916521377677:role/tesserix-platform-production-ConsoleServerApsouth1Role-*" }
      }
    }]
  })
}

# Scoped by ARN, not tag: each store is listed, which is as tight as a tag condition and certain to be enforced.
resource "aws_iam_role_policy" "console_switch" {
  name = "offline"
  role = aws_iam_role.console_switch.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "cloudfront-keyvaluestore:DescribeKeyValueStore",
        "cloudfront-keyvaluestore:GetKey",
        "cloudfront-keyvaluestore:PutKey",
        "cloudfront-keyvaluestore:DeleteKey",
      ]
      Resource = var.offline_kv_store_arns
      },
      # Stop spend: tag-scoped, because SST names some functions without the app prefix.
      {
        Effect = "Allow"
        Action = [
          "lambda:GetFunctionConcurrency",
          "lambda:PutFunctionConcurrency",
          "lambda:DeleteFunctionConcurrency",
        ]
        Resource  = "arn:aws:lambda:ap-south-1:326820228159:function:*"
        Condition = { StringEquals = { "aws:ResourceTag/sst:app" = var.stop_spend_apps } }
      },
      # Finding an app's functions by tag. Read-only; the API takes no resource.
      {
        Effect   = "Allow"
        Action   = ["tag:GetResources"]
        Resource = "*"
    }]
  })
}

output "console_switch_role_arn" {
  value = aws_iam_role.console_switch.arn
}

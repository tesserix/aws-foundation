# The Tesserix console's Cloud costs page (tesserix-home, /platform/costs) reads the
# organisation's bill through this role: Cost Explorer and account names, nothing else.
# Only the console's server Lambda role in the platform account can assume it; SST
# appends a random suffix to that role's name, hence ArnLike.

resource "aws_iam_role" "console_cost_reader" {
  name = "tesserix-console-cost-reader"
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

resource "aws_iam_role_policy" "console_cost_reader" {
  name = "read-costs"
  role = aws_iam_role.console_cost_reader.id
  # Neither service scopes these reads to a resource.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ce:GetCostAndUsage", "ce:GetCostForecast", "organizations:ListAccounts"]
      Resource = "*"
    }]
  })
}

# SST stamps every resource it deploys with these; the console splits costs by sst:app.
# Tags count from activation; a one-time backfill request covers earlier months.
resource "aws_ce_cost_allocation_tag" "sst" {
  for_each = toset(["sst:app", "sst:stage"])
  tag_key  = each.value
  status   = "Active"
}

output "console_cost_reader_role_arn" {
  value = aws_iam_role.console_cost_reader.arn
}

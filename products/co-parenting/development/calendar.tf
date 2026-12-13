variable "enable_calendar" {
  type        = bool
  default     = true
  description = "Development calendar runtime enabled after approved migration 0014 and vault initialization; provider consent still gates external access."
}

resource "aws_iam_role_policy" "calendar" {
  for_each = var.enable_calendar ? {
    api      = aws_iam_role.lambda["api"].id
    delivery = aws_iam_role.workflow["delivery"].id
  } : {}
  name = "co-parenting-development-calendar"
  role = each.value
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.google_oauth.arn }
  ] })
}

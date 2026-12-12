variable "email_provider" {
  type    = string
  default = "resend"
  validation {
    condition     = contains(["resend", "ses"], var.email_provider)
    error_message = "Select one email provider; no automatic failover."
  }
}
resource "aws_secretsmanager_secret" "email" {
  name                    = "co-parenting/development/email-resend"
  recovery_window_in_days = 30
  lifecycle { prevent_destroy = true }
}
resource "aws_iam_role_policy" "email" {
  name = "co-parenting-development-invitation-email"
  role = aws_iam_role.workflow["delivery"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.email.arn },
    { Effect = "Allow", Action = ["ses:SendEmail"], Resource = "arn:aws:ses:ap-south-1:737498657979:identity/tesserix.app", Condition = { StringEquals = { "ses:FromAddress" = "noreply@tesserix.app" } } }
  ] })
}
resource "aws_cloudwatch_event_target" "email" {
  rule  = aws_cloudwatch_event_rule.delivery.name
  arn   = aws_lambda_function.delivery.arn
  input = jsonencode({ action = "email" })
  retry_policy {
    maximum_event_age_in_seconds = 300
    maximum_retry_attempts       = 2
  }
}

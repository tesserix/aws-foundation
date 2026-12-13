variable "alert_recipients" {
  type      = list(string)
  sensitive = true
  validation {
    condition     = length(var.alert_recipients) > 0 && length(var.alert_recipients) <= 10 && length(distinct(var.alert_recipients)) == length(var.alert_recipients) && alltrue([for email in var.alert_recipients : can(regex("^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", email))])
    error_message = "Supply one to ten distinct monitored email addresses."
  }
}

variable "guardduty_budget_usd" {
  type    = number
  default = 10
  validation {
    condition     = var.guardduty_budget_usd > 0 && var.guardduty_budget_usd <= 1000
    error_message = "Set a positive monthly GuardDuty alert threshold no greater than USD 1000."
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  finding_rules = {
    guardduty = {
      pattern = jsonencode({ source = ["aws.guardduty"], "detail-type" = ["GuardDuty Finding"], account = [local.account_id], detail = { severity = [{ numeric = [">=", 4] }] } })
      paths   = { findingId = "$.detail.id", findingType = "$.detail.type", severity = "$.detail.severity" }
      detail  = "{\"id\":<findingId>,\"type\":<findingType>,\"severity\":<severity>}"
    }
    access = {
      pattern = jsonencode({ source = ["aws.access-analyzer"], "detail-type" = ["Access Analyzer Finding"], account = [local.account_id], detail = { status = ["ACTIVE"] } })
      paths   = { findingId = "$.detail.id", status = "$.detail.status" }
      detail  = "{\"id\":<findingId>,\"status\":<status>}"
    }
  }
}

resource "aws_sns_topic" "alerts" {
  name              = "account-security-alerts"
  kms_master_key_id = "alias/aws/sns"
  lifecycle { prevent_destroy = true }
}

resource "aws_sns_topic_subscription" "email" {
  count     = length(nonsensitive(var.alert_recipients))
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_recipients[count.index]
}

resource "aws_sqs_queue" "dead_letter" {
  name                      = "account-security-alert-failures"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600
}

resource "aws_iam_role" "alerts" {
  name = "account-security-alerts"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "lambda.amazonaws.com" }
  }] })
}

resource "aws_cloudwatch_log_group" "alerts" {
  name              = "/aws/lambda/account-security-alerts"
  retention_in_days = 30
}

resource "aws_iam_role_policy" "alerts" {
  role = aws_iam_role.alerts.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["sns:Publish"], Resource = aws_sns_topic.alerts.arn },
    { Effect = "Allow", Action = ["sqs:SendMessage"], Resource = aws_sqs_queue.dead_letter.arn },
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.alerts.arn}:*" },
    { Effect = "Allow", Action = ["kms:Decrypt", "kms:GenerateDataKey*"], Resource = "arn:aws:kms:ap-south-1:${local.account_id}:key/*", Condition = {
      StringEquals               = { "kms:ViaService" = "sns.ap-south-1.amazonaws.com", "kms:CallerAccount" = local.account_id },
      "ForAnyValue:StringEquals" = { "kms:ResourceAliases" = ["alias/aws/sns"] }
    } },
  ] })
}

resource "aws_sns_topic_policy" "alerts" {
  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Sid = "AllowSecurityNotifierPublish", Effect = "Allow", Principal = { AWS = aws_iam_role.alerts.arn }, Action = "sns:Publish", Resource = aws_sns_topic.alerts.arn },
    { Sid = "DenyInsecureTransport", Effect = "Deny", Principal = "*", Action = ["sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:AddPermission", "sns:RemovePermission", "sns:DeleteTopic", "sns:ListSubscriptionsByTopic"], Resource = aws_sns_topic.alerts.arn, Condition = { Bool = { "aws:SecureTransport" = "false" } } },
  ] })
}

data "archive_file" "alerts" {
  type        = "zip"
  source_file = "${path.module}/alerts.mjs"
  output_path = "${path.root}/.terraform/security-alerts.zip"
}

resource "aws_lambda_function" "alerts" {
  function_name                  = "account-security-alerts"
  role                           = aws_iam_role.alerts.arn
  runtime                        = "nodejs24.x"
  architectures                  = ["arm64"]
  handler                        = "alerts.handler"
  filename                       = data.archive_file.alerts.output_path
  source_code_hash               = data.archive_file.alerts.output_base64sha256
  memory_size                    = 128
  timeout                        = 15
  reserved_concurrent_executions = 2
  environment { variables = { TOPIC_ARN = aws_sns_topic.alerts.arn, ACCOUNT_ID = local.account_id, NOTIFICATIONS_ENABLED = tostring(var.enable_metered_monitoring) } }
  depends_on = [aws_iam_role_policy.alerts, aws_cloudwatch_log_group.alerts]
}

resource "aws_lambda_function_event_invoke_config" "alerts" {
  function_name                = aws_lambda_function.alerts.function_name
  maximum_event_age_in_seconds = 3600
  maximum_retry_attempts       = 2
  destination_config {
    on_failure { destination = aws_sqs_queue.dead_letter.arn }
  }
}

resource "aws_cloudwatch_event_rule" "finding" {
  for_each      = local.finding_rules
  name          = "account-security-${each.key}"
  event_pattern = each.value.pattern
  state         = var.enable_metered_monitoring ? "ENABLED" : "DISABLED"
}

resource "aws_lambda_permission" "finding" {
  for_each       = local.finding_rules
  statement_id   = "Allow${each.key}EventRule"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.alerts.function_name
  principal      = "events.amazonaws.com"
  source_arn     = aws_cloudwatch_event_rule.finding[each.key].arn
  source_account = local.account_id
}

resource "aws_cloudwatch_event_target" "finding" {
  for_each = local.finding_rules
  rule     = aws_cloudwatch_event_rule.finding[each.key].name
  arn      = aws_lambda_function.alerts.arn
  input_transformer {
    input_paths    = merge({ account = "$.account", region = "$.region", source = "$.source", id = "$.id", time = "$.time" }, each.value.paths)
    input_template = "{\"account\":<account>,\"region\":<region>,\"source\":<source>,\"id\":<id>,\"time\":<time>,\"detail\":${each.value.detail}}"
  }
  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 10
  }
  depends_on = [aws_lambda_permission.finding]
}

resource "aws_budgets_budget" "guardduty" {
  name         = "account-guardduty-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.guardduty_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  cost_filter {
    name   = "Service"
    values = ["Amazon GuardDuty"]
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_recipients
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_recipients
  }
}

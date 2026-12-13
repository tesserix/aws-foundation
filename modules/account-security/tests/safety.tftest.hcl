mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/account-security-alerts" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:ap-south-1:123456789012:account-security-alerts" }
  }
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:ap-south-1:123456789012:account-security-alert-failures" }
  }
  mock_resource "aws_cloudwatch_event_rule" {
    defaults = { arn = "arn:aws:events:ap-south-1:123456789012:rule/account-security-test" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:ap-south-1:123456789012:function:account-security-alerts" }
  }
}

variables {
  alert_recipients = ["one@example.invalid", "two@example.invalid", "three@example.invalid"]
}

run "account_security_enforces_private_storage_and_detects_threats" {
  command = plan
  assert {
    condition     = module.free_controls.public_access_block_enforced
    error_message = "All four account-wide S3 public access safeguards must be enabled."
  }
  assert {
    condition     = aws_guardduty_detector.this.enable == var.enable_metered_monitoring && aws_guardduty_detector.this.finding_publishing_frequency == "FIFTEEN_MINUTES"
    error_message = "Threat detection must follow the owner's explicit metered-monitoring opt-in."
  }
  assert {
    condition     = module.free_controls.analyzer_type == "ACCOUNT"
    error_message = "Detect resource policies granting public or cross-account access."
  }
}

run "optional_paid_guardduty_features_stay_disabled" {
  command = plan
  assert {
    condition     = length(aws_guardduty_detector_feature.optional) == 7 && alltrue([for feature in aws_guardduty_detector_feature.optional : feature.status == "DISABLED"])
    error_message = "Only base GuardDuty analysis is authorized; optional paid protections must stay disabled."
  }
}

run "alerts_are_encrypted_filtered_and_limited_to_the_owning_account_rules" {
  command = apply
  assert {
    condition     = aws_sns_topic.alerts.kms_master_key_id == "alias/aws/sns" && length(aws_sns_topic_subscription.email) == 3
    error_message = "Send encrypted notifications to every supplied recipient."
  }
  assert {
    condition     = jsondecode(aws_cloudwatch_event_rule.finding["guardduty"].event_pattern).detail.severity[0].numeric == [">=", 4]
    error_message = "Forward medium/high severity GuardDuty findings."
  }
  assert {
    condition     = alltrue([for permission in aws_lambda_permission.finding : permission.source_account != null && permission.source_arn != null && permission.principal == "events.amazonaws.com"])
    error_message = "Only the named account's EventBridge rules may invoke the notifier."
  }
  assert {
    condition     = aws_lambda_function.alerts.timeout <= 15 && aws_lambda_function.alerts.reserved_concurrent_executions == 2
    error_message = "Notification execution must be bounded."
  }
}

run "guardduty_has_a_cost_alert_without_automatically_disabling_detection" {
  command = plan
  assert {
    condition     = tonumber(aws_budgets_budget.guardduty.limit_amount) == 10 && length(aws_budgets_budget.guardduty.notification) == 2
    error_message = "Require actual and forecast alerts on the monthly USD 10 GuardDuty budget."
  }
  assert {
    condition     = alltrue([for target in aws_cloudwatch_event_target.finding : length(keys(target.input_transformer[0].input_paths)) <= 8 && !contains(values(target.input_transformer[0].input_paths), "$.detail")])
    error_message = "Only metadata may enter notification execution and failure storage."
  }
}

run "invalid_alert_recipients_are_rejected" {
  command = plan
  variables { alert_recipients = ["not-an-email"] }
  expect_failures = [var.alert_recipients]
}

run "metered_monitoring_is_disabled_unless_explicitly_opted_in" {
  command = plan
  assert {
    condition     = !aws_guardduty_detector.this.enable && alltrue([for rule in aws_cloudwatch_event_rule.finding : rule.state == "DISABLED"])
    error_message = "Keep the paid detector and automatic email rules disabled under the owner's cost constraint."
  }
}

run "SNS_resource_policy_uses_supported_actions" {
  command = apply
  assert {
    condition = alltrue([for action in flatten([for statement in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : statement.Action]) : contains([
      "sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:AddPermission", "sns:RemovePermission", "sns:DeleteTopic", "sns:ListSubscriptionsByTopic",
    ], action)])
    error_message = "SNS policies must use supported explicit actions instead of the rejected service wildcard."
  }
  assert {
    condition     = aws_lambda_function.alerts.environment[0].variables["NOTIFICATIONS_ENABLED"] == "false"
    error_message = "Queued notifications must also be paused in the Lambda runtime."
  }
}

run "SNS_statements_have_unique_nonempty_IDs_required_by_the_service" {
  command = apply
  assert {
    condition     = length(distinct([for statement in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : try(statement.Sid, "")])) == length(jsondecode(aws_sns_topic_policy.alerts.policy).Statement) && alltrue([for statement in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : try(length(statement.Sid) > 0, false)])
    error_message = "SNS rejects multiple policy statements without unique nonempty Sid fields."
  }
}

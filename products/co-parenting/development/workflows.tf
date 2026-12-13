variable "enable_workflows" {
  type    = bool
  default = true
}
resource "aws_secretsmanager_secret" "worker" {
  name                    = "co-parenting/development/database-worker"
  recovery_window_in_days = 30
  lifecycle { prevent_destroy = true }
}
resource "aws_sns_topic" "events" {
  name                        = "${local.name}-events.fifo"
  fifo_topic                  = true
  content_based_deduplication = false
  kms_master_key_id           = "alias/aws/sns"
  lifecycle { prevent_destroy = true }
}
resource "aws_sqs_queue" "dead" {
  for_each                  = toset(["processing", "publication"])
  name                      = "${local.name}-${each.key}-dead.fifo"
  fifo_queue                = true
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600
  lifecycle { prevent_destroy = true }
}
resource "aws_sqs_queue" "events" {
  name                        = "${local.name}-events.fifo"
  fifo_queue                  = true
  content_based_deduplication = false
  sqs_managed_sse_enabled     = true
  message_retention_seconds   = 1209600
  visibility_timeout_seconds  = 360
  receive_wait_time_seconds   = 20
  redrive_policy              = jsonencode({ deadLetterTargetArn = aws_sqs_queue.dead["processing"].arn, maxReceiveCount = 5 })
  lifecycle { prevent_destroy = true }
}
resource "aws_sqs_queue_redrive_allow_policy" "events" {
  queue_url            = aws_sqs_queue.dead["processing"].id
  redrive_allow_policy = jsonencode({ redrivePermission = "byQueue", sourceQueueArns = [aws_sqs_queue.events.arn] })
}
resource "aws_sqs_queue_policy" "events" {
  for_each  = { work = { url = aws_sqs_queue.events.id, arn = aws_sqs_queue.events.arn }, dead = { url = aws_sqs_queue.dead["publication"].id, arn = aws_sqs_queue.dead["publication"].arn } }
  queue_url = each.value.url
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Principal = { Service = "sns.amazonaws.com" }, Action = "sqs:SendMessage", Resource = each.value.arn, Condition = { ArnEquals = { "aws:SourceArn" = aws_sns_topic.events.arn }, StringEquals = { "aws:SourceAccount" = "737498657979" } } },
    { Effect = "Deny", Principal = "*", Action = "sqs:*", Resource = each.value.arn, Condition = { Bool = { "aws:SecureTransport" = "false" } } }
  ] })
}
resource "aws_sns_topic_subscription" "jobs" {
  topic_arn            = aws_sns_topic.events.arn
  protocol             = "sqs"
  endpoint             = aws_sqs_queue.events.arn
  raw_message_delivery = true
  redrive_policy       = jsonencode({ deadLetterTargetArn = aws_sqs_queue.dead["publication"].arn })
  depends_on           = [aws_sqs_queue_policy.events]
}
locals { workflow_names = toset(["delivery", "workflow-start"]) }
resource "aws_iam_role" "workflow" {
  for_each           = local.workflow_names
  name               = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_cloudwatch_log_group" "workflow" {
  for_each          = local.workflow_names
  name              = "/aws/lambda/${local.name}-${each.key}"
  retention_in_days = 1
}
resource "aws_iam_role_policy" "workflow_base" {
  for_each = local.workflow_names
  role     = aws_iam_role.workflow[each.key].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.workflow[each.key].arn}:*" },
    { Effect = "Allow", Action = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets", "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"], Resource = "*" }
  ] })
}
resource "aws_iam_role_policy" "delivery" {
  role = aws_iam_role.workflow["delivery"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.worker.arn },
    { Effect = "Allow", Action = ["sns:Publish"], Resource = aws_sns_topic.events.arn },
    { Effect = "Allow", Action = ["kms:GenerateDataKey", "kms:Decrypt"], Resource = "arn:aws:kms:ap-south-1:737498657979:key/*", Condition = { StringEquals = { "kms:ViaService" = "sns.ap-south-1.amazonaws.com" }, "ForAnyValue:StringEquals" = { "kms:ResourceAliases" = "alias/aws/sns" } } }
  ] })
}
resource "aws_lambda_function" "delivery" {
  function_name                  = "${local.name}-delivery"
  role                           = aws_iam_role.workflow["delivery"].arn
  runtime                        = "provided.al2023"
  handler                        = "bootstrap"
  architectures                  = ["arm64"]
  filename                       = "${var.artifact_directory}/delivery.zip"
  source_code_hash               = filebase64sha256("${var.artifact_directory}/delivery.zip")
  timeout                        = 45
  memory_size                    = 256
  reserved_concurrent_executions = 1
  publish                        = true
  lifecycle { ignore_changes = [filename, source_code_hash] }
  vpc_config {
    subnet_ids         = [for s in aws_subnet.private : s.id]
    security_group_ids = [aws_security_group.runtime.id]
  }
  environment {
    variables = merge({ DATABASE_SECRET_ARN = aws_secretsmanager_secret.worker.arn, TOPIC_ARN = aws_sns_topic.events.arn, EMAIL_PROVIDER = var.email_provider, EMAIL_SECRET_ARN = aws_secretsmanager_secret.email.arn }, var.enable_calendar ? {
      CALENDAR_SECRET_ARN = aws_secretsmanager_secret.google_oauth.arn
      BASE_URL            = "https://${local.domain}"
    } : {})
  }
  depends_on = [aws_iam_role_policy.workflow_base, aws_iam_role_policy.delivery, aws_iam_role_policy.calendar]
}
resource "aws_iam_role" "state_machine" {
  name               = "${local.name}-workflow"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "states.amazonaws.com" }, Action = "sts:AssumeRole", Condition = { StringEquals = { "aws:SourceAccount" = "737498657979" }, ArnLike = { "aws:SourceArn" = "arn:aws:states:ap-south-1:737498657979:stateMachine:${local.name}-events" } } }] })
}
resource "aws_cloudwatch_log_group" "state_machine" {
  name              = "/aws/vendedlogs/states/${local.name}-events"
  retention_in_days = 1
}
resource "aws_iam_role_policy" "state_machine" {
  role = aws_iam_role.state_machine.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["lambda:InvokeFunction"], Resource = aws_lambda_function.delivery.arn },
    { Effect = "Allow", Action = ["logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery", "logs:DeleteLogDelivery", "logs:ListLogDeliveries", "logs:PutResourcePolicy", "logs:DescribeResourcePolicies", "logs:DescribeLogGroups"], Resource = "*" }
  ] })
}
locals {
  workflow_retry = [{ ErrorEquals = ["States.TaskFailed"], IntervalSeconds = 2, BackoffRate = 2, MaxAttempts = 6, MaxDelaySeconds = 20, JitterStrategy = "FULL" }]
  workflow_catch = [{ ErrorEquals = ["States.ALL"], ResultPath = null, Next = "RecordFailure" }]
}
resource "aws_sfn_state_machine" "events" {
  name     = "${local.name}-events"
  role_arn = aws_iam_role.state_machine.arn
  type     = "STANDARD"
  encryption_configuration { type = "AWS_OWNED_KEY" }
  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.state_machine.arn}:*"
    include_execution_data = false
    level                  = "ERROR"
  }
  definition = jsonencode({
    Comment = "Committed event references only; effects are idempotent in PostgreSQL."
    StartAt = "RecordActivity", TimeoutSeconds = 300
    States = {
      RecordActivity  = { Type = "Task", Resource = "arn:aws:states:::lambda:invoke", TimeoutSeconds = 60, Parameters = { FunctionName = aws_lambda_function.delivery.arn, Payload = { action = "deliver", "eventId.$" = "$.eventId", "attempt.$" = "$.attempt" } }, ResultSelector = { "active.$" = "$.Payload.active" }, ResultPath = "$.delivery", Retry = local.workflow_retry, Catch = local.workflow_catch, Next = "IsActive" }
      IsActive        = { Type = "Choice", Choices = [{ Variable = "$.delivery.active", BooleanEquals = true, Next = "ConfirmDelivery" }], Default = "Superseded" }
      ConfirmDelivery = { Type = "Task", Resource = "arn:aws:states:::lambda:invoke", TimeoutSeconds = 60, Parameters = { FunctionName = aws_lambda_function.delivery.arn, Payload = { action = "confirm", "eventId.$" = "$.eventId", "attempt.$" = "$.attempt" } }, ResultPath = null, Retry = local.workflow_retry, Catch = local.workflow_catch, Next = "Delivered" }
      RecordFailure   = { Type = "Task", Resource = "arn:aws:states:::lambda:invoke", TimeoutSeconds = 60, Parameters = { FunctionName = aws_lambda_function.delivery.arn, Payload = { action = "failed", "eventId.$" = "$.eventId", "attempt.$" = "$.attempt" } }, ResultPath = null, Retry = local.workflow_retry, Next = "Failed" }
      Delivered       = { Type = "Succeed" }
      Superseded      = { Type = "Succeed" }
      Failed          = { Type = "Fail", Error = "DeliveryDeferred", Cause = "Event remains durable for retry or operator redrive." }
    }
  })
  depends_on = [aws_iam_role_policy.state_machine]
  lifecycle { prevent_destroy = true }
}
resource "aws_lambda_function" "workflow_start" {
  function_name                  = "${local.name}-workflow-start"
  role                           = aws_iam_role.workflow["workflow-start"].arn
  runtime                        = "provided.al2023"
  handler                        = "bootstrap"
  architectures                  = ["arm64"]
  filename                       = "${var.artifact_directory}/workflow-start.zip"
  source_code_hash               = filebase64sha256("${var.artifact_directory}/workflow-start.zip")
  timeout                        = 30
  memory_size                    = 256
  reserved_concurrent_executions = 2
  publish                        = true
  lifecycle { ignore_changes = [filename, source_code_hash] }
  vpc_config {
    subnet_ids         = [for s in aws_subnet.private : s.id]
    security_group_ids = [aws_security_group.runtime.id]
  }
  environment { variables = { STATE_MACHINE_ARN = aws_sfn_state_machine.events.arn, QUEUE_ARN = aws_sqs_queue.events.arn } }
  depends_on = [aws_iam_role_policy.workflow_base]
}
resource "aws_iam_role_policy" "workflow_start" {
  role = aws_iam_role.workflow["workflow-start"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["states:StartExecution"], Resource = aws_sfn_state_machine.events.arn },
    { Effect = "Allow", Action = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"], Resource = aws_sqs_queue.events.arn }
  ] })
}
resource "aws_lambda_event_source_mapping" "workflows" {
  event_source_arn        = aws_sqs_queue.events.arn
  function_name           = aws_lambda_function.workflow_start.arn
  enabled                 = var.enable_workflows
  batch_size              = 1
  function_response_types = ["ReportBatchItemFailures"]
  depends_on              = [aws_iam_role_policy.workflow_start]
}
resource "aws_cloudwatch_event_rule" "delivery" {
  name                = "${local.name}-outbox"
  schedule_expression = "rate(1 minute)"
  state               = var.enable_workflows ? "ENABLED" : "DISABLED"
}
resource "aws_cloudwatch_event_target" "delivery" {
  rule  = aws_cloudwatch_event_rule.delivery.name
  arn   = aws_lambda_function.delivery.arn
  input = jsonencode({ action = "dispatch" })
  retry_policy {
    maximum_event_age_in_seconds = 300
    maximum_retry_attempts       = 2
  }
}
resource "aws_lambda_permission" "delivery_schedule" {
  statement_id   = "OutboxSchedule"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.delivery.function_name
  principal      = "events.amazonaws.com"
  source_arn     = aws_cloudwatch_event_rule.delivery.arn
  source_account = "737498657979"
}
resource "aws_cloudwatch_metric_alarm" "dead_letters" {
  for_each            = aws_sqs_queue.dead
  alarm_name          = "${local.name}-${each.key}-dead-letter"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = each.value.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
resource "aws_cloudwatch_metric_alarm" "queue_age" {
  alarm_name          = "${local.name}-queue-age"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  dimensions          = { QueueName = aws_sqs_queue.events.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 300
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
output "workflow_config" { value = { state_machine_arn = aws_sfn_state_machine.events.arn, topic_arn = aws_sns_topic.events.arn, queue_url = aws_sqs_queue.events.url, worker_secret_arn = aws_secretsmanager_secret.worker.arn } }

resource "aws_cloudwatch_metric_alarm" "outbox" {
  for_each            = { failed = { metric = "OutboxFailed", threshold = 0 }, age = { metric = "OutboxOldestSeconds", threshold = 600 } }
  alarm_name          = "${local.name}-outbox-${each.key}"
  namespace           = "CoParenting/Development"
  metric_name         = each.value.metric
  dimensions          = { Service = "co-parenting" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
resource "aws_cloudwatch_metric_alarm" "workflow_errors" {
  for_each            = local.workflow_names
  alarm_name          = "${local.name}-${each.key}-errors"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = "${local.name}-${each.key}" }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}

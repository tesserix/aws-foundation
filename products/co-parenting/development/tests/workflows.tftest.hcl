mock_provider "aws" {
  alias = "auth_certificate"
  mock_resource "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:737498657979:certificate/22222222-2222-2222-2222-222222222222", domain_validation_options = [{ domain_name = "auth.co-parenting-dev.tesserix.app", resource_record_name = "_validation.auth.co-parenting-dev.tesserix.app", resource_record_type = "CNAME", resource_record_value = "validation.acm-validations.aws" }] }
  }
  mock_resource "aws_acm_certificate_validation" { defaults = { certificate_arn = "arn:aws:acm:us-east-1:737498657979:certificate/22222222-2222-2222-2222-222222222222" } }
}
mock_provider "cloudflare" {}
mock_provider "aws" {
  mock_resource "aws_sns_topic" { defaults = { arn = "arn:aws:sns:ap-south-1:737498657979:co-parenting-development-events.fifo" } }
  mock_resource "aws_sqs_queue" { defaults = { arn = "arn:aws:sqs:ap-south-1:737498657979:co-parenting-development-events.fifo" } }
  mock_resource "aws_cloudwatch_event_rule" { defaults = { arn = "arn:aws:events:ap-south-1:737498657979:rule/co-parenting-development-events" } }

  mock_resource "aws_cognito_user_pool" { defaults = { arn = "arn:aws:cognito-idp:ap-south-1:737498657979:userpool/ap-south-1_test" } }
  mock_resource "aws_s3_bucket" { defaults = { arn = "arn:aws:s3:::co-parenting-development-files-737498657979" } }
  mock_resource "aws_acm_certificate_validation" { defaults = { certificate_arn = "arn:aws:acm:ap-south-1:737498657979:certificate/11111111-1111-1111-1111-111111111111" } }

  mock_resource "aws_route53_zone" { defaults = { name_servers = ["ns-1.example.net", "ns-2.example.net", "ns-3.example.net", "ns-4.example.net"] } }

  mock_resource "aws_iam_role" { defaults = { arn = "arn:aws:iam::737498657979:role/co-parenting-development-test" } }
  mock_resource "aws_lambda_function" { defaults = { arn = "arn:aws:lambda:ap-south-1:737498657979:function:co-parenting-development-test" } }
  mock_resource "aws_secretsmanager_secret" { defaults = { arn = "arn:aws:secretsmanager:ap-south-1:737498657979:secret:co-parenting/development/test-Abc123" } }
  mock_resource "aws_cloudwatch_log_group" { defaults = { arn = "arn:aws:logs:ap-south-1:737498657979:log-group:/aws/lambda/co-parenting-development-test" } }

  mock_resource "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:ap-south-1:737498657979:certificate/11111111-1111-1111-1111-111111111111", domain_validation_options = [{ domain_name = "co-parenting-dev.tesserix.app", resource_record_name = "_validation.co-parenting-dev.tesserix.app", resource_record_type = "CNAME", resource_record_value = "validation.acm-validations.aws" }] }
  }
}
variables {
  artifact_directory = "tests/fixtures"
  enable_api         = false
  google_enabled     = false
  enable_workflows   = false
}
override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "737498657979" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["instance-id"]
  values = { value = "development-shared-postgres" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["resource-id"]
  values = { value = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["security-group-id"]
  values = { value = "sg-037df605d505c5856" }
}
override_data {
  target = data.aws_db_instance.shared
  values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", engine = "postgres", publicly_accessible = false, storage_encrypted = true }
}
run "durable_delivery_is_private_bounded_and_recoverable" {
  command = apply
  assert {
    condition     = aws_sfn_state_machine.events.type == "STANDARD" && jsondecode(aws_sfn_state_machine.events.definition).TimeoutSeconds == 300
    error_message = "Use a bounded durable Standard workflow."
  }
  assert {
    condition     = aws_sqs_queue.events.fifo_queue && aws_sqs_queue.events.sqs_managed_sse_enabled && aws_sqs_queue.events.message_retention_seconds == 1209600 && jsondecode(aws_sqs_queue.events.redrive_policy).maxReceiveCount == 5
    error_message = "Retain encrypted FIFO jobs and bounded dead-letter handling."
  }
  assert {
    condition     = aws_sns_topic.events.fifo_topic && aws_sns_topic.events.kms_master_key_id == "alias/aws/sns" && aws_sns_topic_subscription.jobs.protocol == "sqs" && aws_sns_topic_subscription.jobs.raw_message_delivery
    error_message = "SNS must be private encrypted jobs, not email/SMS."
  }
  assert {
    condition     = !aws_lambda_event_source_mapping.workflows.enabled && aws_cloudwatch_event_rule.delivery.state == "DISABLED" && length(aws_lambda_function.delivery.vpc_config[0].subnet_ids) == 2 && length(aws_lambda_function.workflow_start.vpc_config[0].subnet_ids) == 2
    error_message = "Bootstrap triggers disabled and keep all functions in product private subnets."
  }
  assert {
    condition     = aws_lambda_function.delivery.reserved_concurrent_executions == 1 && aws_ssm_parameter.connection_budget.value == "8"
    error_message = "Isolate worker concurrency within the database budget."
  }
}

run "invitation_email_uses_worker_only_credentials_and_explicit_provider" {
  command = apply
  assert {
    condition     = aws_lambda_function.delivery.environment[0].variables.EMAIL_PROVIDER == "resend" && aws_lambda_function.delivery.environment[0].variables.EMAIL_SECRET_ARN == aws_secretsmanager_secret.email.arn
    error_message = "Only the delivery worker receives the email secret reference."
  }
  assert {
    condition     = jsondecode(aws_cloudwatch_event_target.email.input).action == "email" && aws_cloudwatch_event_target.email.rule == aws_cloudwatch_event_rule.delivery.name
    error_message = "Email jobs use their own bounded scheduled invocation."
  }
}

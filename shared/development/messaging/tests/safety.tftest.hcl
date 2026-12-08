mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "737498657979" } }
}
override_resource {
  target          = aws_secretsmanager_secret.resend
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:ap-south-1:737498657979:secret:/shared/development/resend/api-key-test12" }
}
run "shared_dev_credential_contract" {
  command = plan
  assert {
    condition     = aws_secretsmanager_secret.resend.name == "/shared/development/resend/api-key" && aws_secretsmanager_secret.resend.recovery_window_in_days == 30
    error_message = "The shared credential must remain recoverable and dev-specific."
  }
  assert {
    condition     = aws_ssm_parameter.resend_arn.type == "String" && aws_ssm_parameter.resend_arn.value == aws_secretsmanager_secret.resend.arn
    error_message = "Only the secret ARN may be published as metadata."
  }
}
run "reject_foreign_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "329930151578" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

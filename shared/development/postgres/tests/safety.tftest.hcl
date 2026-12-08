mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "737498657979" } }
}

override_resource {
  target = aws_db_snapshot.final
  values = { id = "development-mark8ly-final-20261208-091721" }
}

run "retain_source_recovery_material" {
  command = plan
  assert {
    condition     = aws_db_snapshot.final.db_snapshot_identifier == "development-mark8ly-final-20261208-091721" && aws_db_snapshot.final.db_instance_identifier == "development-dbinstance"
    error_message = "Legacy recovery must refer to the exact final source snapshot."
  }
  assert {
    condition     = aws_secretsmanager_secret.master.recovery_window_in_days == 30 && aws_secretsmanager_secret.master.name == "mark8ly-development-DbProxySecret-btrtwbxf"
    error_message = "Retain the source master credential for snapshot recovery."
  }
}

run "reject_another_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "838547582458" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

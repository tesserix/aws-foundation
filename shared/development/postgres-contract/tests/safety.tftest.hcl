mock_provider "aws" {
  mock_data "aws_db_instances" {
    defaults = { instance_identifiers = ["mark8ly-development-dbinstance-ddaaokfm"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "737498657979" }
  }
  mock_data "aws_db_instance" {
    defaults = {
      db_instance_identifier = "mark8ly-development-dbinstance-ddaaokfm"
      address                = "verified.example.rds.amazonaws.com"
      port                   = 5432
      resource_id            = "db-INTIDZYQMZQ65HSYHGPVRMOYII"
      storage_encrypted      = true
      publicly_accessible    = false
      vpc_security_groups    = ["sg-03269522663f1e0c4"]
    }
  }
}

run "publish_only_existing_instance_metadata" {
  command = plan
  assert {
    condition     = aws_ssm_parameter.metadata["endpoint"].value == "verified.example.rds.amazonaws.com" && aws_ssm_parameter.metadata["port"].value == "5432"
    error_message = "Consumers need the actual existing RDS address and port."
  }
  assert {
    condition     = length(aws_ssm_parameter.metadata) == 5 && alltrue([for p in aws_ssm_parameter.metadata : p.type == "String"])
    error_message = "This contract publishes only five non-secret metadata fields."
  }
}

run "reject_different_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-different-instance", storage_encrypted = true, publicly_accessible = false, vpc_security_groups = ["sg-03269522663f1e0c4"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_public_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-INTIDZYQMZQ65HSYHGPVRMOYII", storage_encrypted = true, publicly_accessible = true, vpc_security_groups = ["sg-03269522663f1e0c4"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_unencrypted_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-INTIDZYQMZQ65HSYHGPVRMOYII", storage_encrypted = false, publicly_accessible = false, vpc_security_groups = ["sg-03269522663f1e0c4"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_another_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "838547582458" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_a_changed_security_group" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-INTIDZYQMZQ65HSYHGPVRMOYII", storage_encrypted = true, publicly_accessible = false, vpc_security_groups = ["sg-foreign"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

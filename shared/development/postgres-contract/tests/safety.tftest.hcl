mock_provider "aws" {
  mock_data "aws_db_instances" {
    defaults = { instance_identifiers = ["development-shared-postgres"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "737498657979" }
  }
  mock_data "aws_db_instance" {
    defaults = {
      db_instance_identifier = "development-shared-postgres"
      address                = "verified.example.rds.amazonaws.com"
      port                   = 5432
      resource_id            = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU"
      storage_encrypted      = true
      publicly_accessible    = false
      vpc_security_groups    = ["sg-0123456789abcdef0"]
    }
  }
  mock_data "aws_ssm_parameter" { defaults = { value = "nonsecret-test-metadata", type = "String" } }
  mock_data "aws_security_group" { defaults = { vpc_id = "vpc-0bdd0f13b1cb22fdd" } }

}

override_data {
  target = data.aws_ssm_parameter.next["postgres/security-group-id"]
  values = { value = "sg-0123456789abcdef0", type = "String" }
}
override_data {
  target = data.aws_ssm_parameter.next["network/vpc-id"]
  values = { value = "vpc-0bdd0f13b1cb22fdd", type = "String" }
}
override_resource {
  target = aws_ssm_parameter.network["vpc-id"]
  values = { id = "/platform/network/vpc-id" }
}
override_resource {
  target = aws_ssm_parameter.network["private-subnet-ids"]
  values = { id = "/platform/network/private-subnet-ids" }
}

run "publish_only_existing_instance_metadata" {
  command = plan
  assert {
    condition     = aws_ssm_parameter.metadata["endpoint"].value == "verified.example.rds.amazonaws.com" && aws_ssm_parameter.metadata["port"].value == "5432"
    error_message = "Consumers need the actual existing RDS address and port."
  }
  assert {
    condition     = length(aws_ssm_parameter.metadata) == 7 && alltrue([for p in aws_ssm_parameter.metadata : p.type == "String"])
    error_message = "This contract publishes only non-secret shared-service metadata."
  }
}

run "reject_different_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-different-instance", storage_encrypted = true, publicly_accessible = false, vpc_security_groups = ["sg-0123456789abcdef0"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_public_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", storage_encrypted = true, publicly_accessible = true, vpc_security_groups = ["sg-0123456789abcdef0"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_unencrypted_database" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", storage_encrypted = false, publicly_accessible = false, vpc_security_groups = ["sg-0123456789abcdef0"] }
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
    values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", storage_encrypted = true, publicly_accessible = false, vpc_security_groups = ["sg-foreign"] }
  }
  expect_failures = [data.aws_db_instance.shared]
}

run "reject_another_network" {
  command = plan
  override_data {
    target = data.aws_security_group.shared
    values = { vpc_id = "vpc-00fc458c02b82ce74" }
  }
  expect_failures = [data.aws_security_group.shared]
}
run "reject_secret_metadata" {
  command = plan
  override_data {
    target = data.aws_ssm_parameter.next["postgres/admin-secret-arn"]
    values = { value = "synthetic-ciphertext", type = "SecureString" }
  }
  expect_failures = [data.aws_ssm_parameter.next]
}

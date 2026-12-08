mock_provider "aws" {
  mock_data "aws_db_instances" {
    defaults = { instance_identifiers = ["mark8ly-development-dbinstance-ddaaokfm"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "737498657979" }
  }
  mock_data "aws_db_instance" {
    defaults = { resource_id = "db-INTIDZYQMZQ65HSYHGPVRMOYII", storage_encrypted = true, publicly_accessible = false, engine_version = "17.9" }
  }
}
mock_provider "external" {
  mock_data "external" {
    defaults = { result = { released = "true" } }
  }
}

override_resource {
  target          = aws_security_group.roamie
  override_during = plan
  values          = { id = "sg-0123456789abcdef0" }
}
override_resource {
  target = aws_db_instance.shared
  values = { id = "mark8ly-development-dbinstance-ddaaokfm", resource_id = "db-INTIDZYQMZQ65HSYHGPVRMOYII" }
}

run "still_finds_the_same_instance_after_rename" {
  command = plan
  override_data {
    target = data.aws_db_instances.shared
    values = { instance_identifiers = ["development-dbinstance"] }
  }
  assert {
    condition     = data.aws_db_instance.existing.db_instance_identifier == "development-dbinstance" && aws_db_instance.shared.identifier == "development-dbinstance"
    error_message = "Discovery must follow the immutable resource ID before and after renaming."
  }
  assert {
    condition     = aws_ssm_parameter.roamie_security_group.name == "/platform/postgres/clients/roamie/security-group-id" && aws_ssm_parameter.roamie_security_group.type == "String"
    error_message = "Roamie must reference its approved foundation-owned client group."
  }
}
override_resource {
  target = aws_db_subnet_group.shared
  values = { id = "mark8ly-development-dbsubnetgroup-fzunubcz" }
}
override_resource {
  target = aws_db_parameter_group.shared
  values = { id = "mark8ly-development-dbparametergroup-huaanwod" }
}
override_resource {
  target = aws_security_group.database
  values = { id = "sg-03269522663f1e0c4" }
}
override_resource {
  target = aws_secretsmanager_secret.master
  values = { arn = "arn:aws:secretsmanager:ap-south-1:737498657979:secret:mark8ly-development-DbProxySecret-btrtwbxf-2Hm0YD" }
}

run "shared_instance_is_retained_and_private" {
  command = plan
  assert {
    condition     = aws_db_instance.shared.engine_version == "17.9"
    error_message = "The ownership handoff must preserve the exact running engine version."
  }
  assert {
    condition     = aws_db_instance.shared.identifier == "development-dbinstance" && !aws_db_instance.shared.publicly_accessible && aws_db_instance.shared.storage_encrypted
    error_message = "Rename the retained private encrypted instance to the shared development name."
  }
  assert {
    condition     = !aws_db_instance.shared.deletion_protection && !aws_db_instance.shared.skip_final_snapshot && aws_db_instance.shared.final_snapshot_identifier == "development-mark8ly-retired-20261208" && aws_db_instance.shared.backup_retention_period >= 7
    error_message = "Named legacy Mark8ly retirement must retain its encrypted final snapshot."
  }
  assert {
    condition     = length(one(aws_security_group.database.ingress).cidr_blocks) == 0 && length(one(aws_security_group.database.ingress).security_groups) == 4
    error_message = "Allow the existing clients and Roamie through approved security groups, never a whole-VPC CIDR."
  }
  assert {
    condition     = anytrue([for p in aws_db_parameter_group.shared.parameter : p.name == "rds.force_ssl" && p.value == "1"])
    error_message = "The shared server must require TLS."
  }
  assert {
    condition     = !aws_db_instance.shared.auto_minor_version_upgrade && aws_db_instance.shared.performance_insights_enabled && aws_db_instance.shared.performance_insights_retention_period == 7
    error_message = "Adoption must preserve existing maintenance policy and enabled performance monitoring."
  }
}

run "refuse_two_active_owners" {
  command = plan
  override_data {
    target = data.external.ownership
    values = { result = { released = "false" } }
  }
  expect_failures = [terraform_data.ownership_gate]
}

run "reject_another_instance" {
  command = plan
  override_data {
    target = data.aws_db_instance.existing
    values = { resource_id = "db-foreign", storage_encrypted = true, publicly_accessible = false }
  }
  expect_failures = [data.aws_db_instance.existing]
}

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "737498657979" }
  }


}
mock_provider "cloudinit" {}
mock_provider "external" {
  mock_data "external" {
    defaults = { result = { verified = "true" } }
  }
}
override_module {
  target = module.network
  outputs = {
    vpc_id                = "vpc-0123456789abcdef0"
    private_subnet_ids    = ["subnet-00000000000000003", "subnet-00000000000000004", "subnet-00000000000000006"]
    public_subnet_ids     = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000005"]
    nat_security_group_id = "sg-0123456789abcdef0"
  }
}
override_data {
  target = data.aws_db_snapshot.seed
  values = jsondecode(file("tests/seed.json"))
}
variables {
  seed_snapshot_identifier = "development-shared-seed-test"
}
run "parallel_target_is_private_shared_and_preserves_source" {
  command = plan
  assert {
    condition     = aws_db_instance.shared.identifier == "development-shared-postgres" && aws_db_instance.shared.snapshot_identifier == "arn:aws:rds:ap-south-1:737498657979:snapshot:development-shared-seed-test"
    error_message = "Create a separate shared instance from the verified dev snapshot."
  }
  assert {
    condition     = aws_db_instance.shared.storage_encrypted && !aws_db_instance.shared.publicly_accessible && aws_db_instance.shared.manage_master_user_password && aws_db_instance.shared.deletion_protection && !aws_db_instance.shared.skip_final_snapshot
    error_message = "The parallel target needs private encrypted storage, managed master credentials and retention."
  }
  assert {
    condition     = aws_db_instance.shared.availability_zone == "ap-south-1c"
    error_message = "Use the Mumbai zone that AWS reports has shared micro RDS capacity."
  }
  assert {
    condition     = aws_db_instance.shared.instance_class == "db.t4g.micro" && aws_db_instance.shared.allocated_storage == 20 && aws_db_instance.shared.max_allocated_storage == 20 && !aws_db_instance.shared.multi_az
    error_message = "Keep shared dev at one micro instance and 20 GiB, without automatic storage growth."
  }
  assert {
    condition     = toset(keys(aws_security_group.client)) == toset(["mark8ly", "roamie", "helivanta"])
    error_message = "Each requested product needs its own client group on the shared development network."
  }
  assert {
    condition     = jsondecode(aws_ssm_parameter.postgres["connection-budget"].value).helivanta == 8
    error_message = "Helivanta must have an explicit eight-connection dev budget."
  }

  assert {
    condition     = aws_ssm_parameter.postgres["instance-id"].name == "/platform/development-next/postgres/instance-id" && aws_ssm_parameter.public_subnets.name == "/platform/development-next/network/public-subnet-ids"
    error_message = "Existing network/database contract names must remain unchanged."
  }
}

run "reject_foreign_snapshot_provenance" {
  command = plan
  override_data {
    target = data.aws_db_snapshot.seed
    values = merge(jsondecode(file("tests/seed.json")), { tags = { "source-resource-id" = "db-foreign" } })
  }
  expect_failures = [data.aws_db_snapshot.seed]
}
run "reject_unencrypted_snapshot" {
  command = plan
  override_data {
    target = data.aws_db_snapshot.seed
    values = merge(jsondecode(file("tests/seed.json")), { encrypted = false })
  }
  expect_failures = [data.aws_db_snapshot.seed]
}
run "reject_incomplete_snapshot" {
  command = plan
  override_data {
    target = data.aws_db_snapshot.seed
    values = merge(jsondecode(file("tests/seed.json")), { status = "creating" })
  }
  expect_failures = [data.aws_db_snapshot.seed]
}
run "reject_other_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "838547582458" }
  }
  expect_failures = [data.aws_caller_identity.current]
}
run "reject_recreated_source" {
  command = plan
  override_data {
    target = data.external.provenance
    values = { result = { verified = "false" } }
  }
  expect_failures = [data.aws_db_snapshot.seed]
}
run "reject_non_postgres_port" {
  command = plan
  override_data {
    target = data.aws_db_snapshot.seed
    values = merge(jsondecode(file("tests/seed.json")), { port = 1234 })
  }
  expect_failures = [data.aws_db_snapshot.seed]
}

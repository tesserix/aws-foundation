mock_provider "aws" {
  mock_data "aws_ssm_parameter" {
    defaults = { value = "subnet-00000000000000003,subnet-00000000000000004" }
  }
  mock_data "aws_security_group" {
    defaults = { id = "sg-0123456789abcdef0" }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:ap-south-1:916521377677:secret:rds!db-test" }] }
  }
}
mock_provider "aws" {
  alias = "us_east_1"
}

run "postgres_is_private_retained_and_reachable_only_from_named_groups" {
  command = plan
  assert {
    condition     = aws_db_instance.platform.storage_encrypted && !aws_db_instance.platform.publicly_accessible && aws_db_instance.platform.manage_master_user_password && aws_db_instance.platform.deletion_protection && !aws_db_instance.platform.skip_final_snapshot && aws_db_instance.platform.backup_retention_period >= 14
    error_message = "Platform Postgres must be private, encrypted, with managed master credentials and retention."
  }
  assert {
    condition     = length(aws_security_group.database.ingress) == 1 && alltrue([for r in aws_security_group.database.ingress : length(coalesce(r.cidr_blocks, [])) == 0 && r.from_port == 5432])
    error_message = "Database ingress is security groups only, never CIDR ."
  }
  assert {
    condition     = aws_ssm_parameter.postgres["resource-id"].name == "/platform/postgres/resource-id" && aws_ssm_parameter.client["tesserix"].name == "/platform/postgres/clients/tesserix/security-group-id"
    error_message = "Keep the same SSM contract as prod."
  }
}

run "waf_starts_in_count_mode" {
  command = plan
  assert {
    condition     = aws_wafv2_web_acl.cloudfront.scope == "CLOUDFRONT" && aws_db_instance.platform.instance_class == "db.t4g.micro"
    error_message = "Edge ACL for CloudFront; smallest instance."
  }
  assert {
    condition     = alltrue([for r in aws_wafv2_web_acl.cloudfront.rule : length(r.override_action) > 0 ? length(r.override_action[0].count) == 1 : length(r.action[0].count) == 1])
    error_message = "With waf_block = false every rule only counts."
  }
}

run "waf_block_mode_blocks" {
  command = plan
  variables { waf_block = true }
  assert {
    condition     = alltrue([for r in aws_wafv2_web_acl.cloudfront.rule : length(r.override_action) > 0 ? length(r.override_action[0].none) == 1 : length(r.action[0].block) == 1])
    error_message = "With waf_block = true managed groups use their own actions and rate rules block."
  }
}

run "gateway_adapter_is_immutable_and_scanned" {
  command = plan
  assert {
    condition     = aws_ecr_repository.gateway.name == "agentgateway-adapter" && aws_ecr_repository.gateway.image_tag_mutability == "IMMUTABLE" && aws_ecr_repository.gateway.image_scanning_configuration[0].scan_on_push && !aws_ecr_repository.gateway.force_delete
    error_message = "Use one protected platform registry for the regional gateway adapter."
  }
}

run "registry_artifact_and_database_isolation" {
  command = plan
  assert {
    condition     = aws_ecr_repository.registry.image_tag_mutability == "IMMUTABLE" && aws_ecr_repository.registry.image_scanning_configuration[0].scan_on_push && contains(keys(aws_security_group.client), "agentic-registry")
    error_message = "The registry requires scanned immutable images and its own Postgres client group."
  }
}
run "registry_database_budget" {
  command = plan
  assert {
    condition     = one(aws_security_group.client["agentic-registry"].egress).from_port == 5432 && one(aws_security_group.client["agentic-registry"].egress).to_port == 5432 && jsondecode(local.postgres.connection-budget)["agentic-registry"] == 6
    error_message = "Limit database egress and leave headroom on the shared micro instance."
  }
}

override_resource {
  target = aws_ecr_repository.gateway
}
override_resource {
  target = aws_ecr_repository.registry
}
override_resource {
  target = aws_security_group.client["agentic-registry"]
}
override_resource {
  target = aws_ssm_parameter.client["agentic-registry"]
}

run "gateway_database_budget" {
  command = plan
  assert {
    condition = (
      one(aws_security_group.client["agentgateway"].egress).from_port == 5432 &&
      one(aws_security_group.client["agentgateway"].egress).to_port == 5432 &&
      jsondecode(local.postgres.connection-budget)["agentgateway"] == 6
    )
    error_message = "Allow two database connections for each of at most three gateway tasks."
  }
}
override_resource {
  target = aws_security_group.client["agentgateway"]
}
override_resource {
  target = aws_ssm_parameter.client["agentgateway"]
}

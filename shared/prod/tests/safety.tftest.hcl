mock_provider "aws" {
  mock_data "aws_ssm_parameter" {
    defaults = { value = "subnet-00000000000000003,subnet-00000000000000004" }
  }
  mock_data "aws_security_group" {
    defaults = { id = "sg-0123456789abcdef0" }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:ap-south-1:838547582458:secret:rds!db-test" }] }
  }
}
mock_provider "aws" {
  alias = "us_east_1"
}

run "postgres_is_private_retained_and_reachable_only_from_named_groups" {
  command = plan
  assert {
    condition     = aws_db_instance.prod.storage_encrypted && !aws_db_instance.prod.publicly_accessible && aws_db_instance.prod.manage_master_user_password && aws_db_instance.prod.deletion_protection && !aws_db_instance.prod.skip_final_snapshot && aws_db_instance.prod.backup_retention_period >= 14
    error_message = "Prod Postgres must be private, encrypted, with managed master credentials and retention."
  }
  assert {
    condition     = length(aws_security_group.database.ingress) == 1 && alltrue([for r in aws_security_group.database.ingress : length(coalesce(r.cidr_blocks, [])) == 0 && r.from_port == 5432])
    error_message = "Database ingress is security groups only, never CIDR (the VPC is shared by every product)."
  }
  assert {
    condition     = aws_ssm_parameter.postgres["resource-id"].name == "/platform/postgres/resource-id" && aws_ssm_parameter.client["mark8ly"].name == "/platform/postgres/clients/mark8ly/security-group-id"
    error_message = "Keep the SSM contract mark8ly reads on every stage."
  }
}

run "waf_starts_in_count_mode" {
  command = plan
  assert {
    condition     = aws_wafv2_web_acl.cloudfront.scope == "CLOUDFRONT" && aws_wafv2_web_acl.cognito.scope == "REGIONAL"
    error_message = "Edge ACL for CloudFront, regional ACL for Cognito."
  }
  assert {
    condition     = alltrue([for r in aws_wafv2_web_acl.cloudfront.rule : length(r.override_action) > 0 ? length(r.override_action[0].count) == 1 : length(r.action[0].count) == 1]) && alltrue([for r in aws_wafv2_web_acl.cognito.rule : length(r.override_action) > 0 ? length(r.override_action[0].count) == 1 : length(r.action[0].count) == 1])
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

mock_provider "aws" {
  mock_data "aws_ssm_parameter" {
    defaults = { value = "subnet-00000000000000003,subnet-00000000000000004" }
  }
  mock_data "aws_security_group" {
    defaults = { id = "sg-0123456789abcdef0" }
  }
  mock_data "aws_route_table" { defaults = { routes = [] } }
  mock_resource "aws_security_group" { defaults = { egress = [] } }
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

run "roamie_private_production" {
  command = apply
  assert {
    condition = (
      toset([for s in aws_subnet.roamie : s.cidr_block]) == toset(["10.10.20.0/26", "10.10.20.64/26"]) &&
      length(distinct([for s in aws_subnet.roamie : s.availability_zone])) == 2 &&
      alltrue([for s in aws_subnet.roamie : !s.map_public_ip_on_launch]) &&
      length(aws_route_table_association.roamie) == 2
    )
    error_message = "Roamie requires two dedicated private subnets on existing private routes."
  }
  assert {
    condition = (
      aws_ssm_parameter.client["roamie"].name == "/platform/postgres/clients/roamie/security-group-id" &&
      jsondecode(aws_ssm_parameter.postgres["connection-budget"].value) == { mark8ly = 20, roamie = 6 } &&
      length(aws_security_group.client["roamie"].egress) == 0 &&
      aws_vpc_security_group_egress_rule.roamie_db.to_port == 5432 &&
      aws_vpc_security_group_egress_rule.roamie_db.ip_protocol == "tcp"
    )
    error_message = "Limit Roamie to the dedicated DB client group, Postgres port and six connections."
  }
}

run "roamie_github_is_environment_bound" {
  command = plan
  assert {
    condition = jsondecode(aws_iam_role.roamie_deploy.assume_role_policy).Statement[0].Condition.StringEquals == {
      "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
      "token.actions.githubusercontent.com:sub" = "repo:tesserix@263674381/roamie@1387237581:environment:production"
    }
    error_message = "Require the exact immutable production subject and AWS audience."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.roamie_deploy.policy).Statement :
      alltrue([for a in s.Action : contains(["ecr:GetAuthorizationToken", "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeImages", "ecr:DescribeRepositories", "lambda:GetFunctionConfiguration", "lambda:UpdateFunctionCode"], a)]) &&
      (s.Resource == "*" ? (length(s.Action) == 1 && s.Action[0] == "ecr:GetAuthorizationToken") : contains([
        "arn:aws:ecr:ap-south-1:838547582458:repository/roamie-production-api",
        "arn:aws:lambda:ap-south-1:838547582458:function:roamie-production-api"
      ], s.Resource))
    ])
    error_message = "Only the Roamie repository and API may be deployed."
  }
}

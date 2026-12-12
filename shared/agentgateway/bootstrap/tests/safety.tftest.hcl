mock_provider "aws" {
  override_during = plan
  mock_resource "aws_iam_policy" { defaults = { arn = "arn:aws:iam::838547582458:policy/agentgateway-production-workloads" } }
}
variables {
  state_bucket_arn = "arn:aws:s3:::synthetic-state"
}

run "github_trust_uses_verified_immutable_production_subject" {
  command = plan
  variables { enable_github_deployment = true }
  assert {
    condition     = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[1].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:tesserix@263674381/aws-foundation@1487723365:environment:production"
    error_message = "The live repository uses immutable OIDC subjects; a name-only subject cannot authenticate."
  }
  assert {
    condition     = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Principal.AWS == ["arn:aws:iam::838547582458:role/OrganizationAccountAccessRole"]
    error_message = "Human deployments must enter through the existing member-account foundation role."
  }
}

run "deployment_cannot_remove_boundary_or_touch_other_roles" {
  command = plan
  assert {
    condition     = jsondecode(aws_iam_role_policy.deploy.policy).Statement[0].Condition.StringEquals["iam:PermissionsBoundary"] == "arn:aws:iam::838547582458:policy/agentgateway-production-workloads" && length(jsondecode(aws_iam_role_policy.deploy.policy).Statement[0].Resource) == 3 && !strcontains(aws_iam_role_policy.deploy.policy, "DeleteRolePermissionsBoundary")
    error_message = "Deployment must be restricted to three bounded workload roles."
  }
  assert {
    condition     = !strcontains(aws_iam_role.deploy.assume_role_policy, ":root") && !strcontains(aws_iam_role.deploy.assume_role_policy, "token.actions.githubusercontent.com")
    error_message = "No account-root trust or automatic GitHub deployment trust."
  }
}

run "reject_wildcard_trust" {
  command = plan
  variables { deployment_principal_arns = ["arn:aws:iam::329930151578:role/*"] }
  expect_failures = [var.deployment_principal_arns]
}

mock_provider "aws" {
  override_during = plan
  mock_resource "aws_iam_policy" { defaults = { arn = "arn:aws:iam::838547582458:policy/agentgateway-production-workloads" } }
}
variables {
  state_bucket_arn          = "arn:aws:s3:::synthetic-state"
  deployment_principal_arns = ["arn:aws:iam::329930151578:role/SyntheticApprovedDeployer"]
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

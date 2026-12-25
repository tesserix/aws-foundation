mock_provider "aws" {}
run "deployment_trust_and_scope" {
  command = plan
  assert {
    condition = alltrue([for env, role in aws_iam_role.delivery :
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:tesserix@263674381/aws-foundation@1487723365:environment:${env}"
    ])
    error_message = "Only protected GitHub environments in aws-foundation may assume these roles."
  }
  assert {
    condition = alltrue([for statement in jsondecode(aws_iam_role_policy.delivery["production-plan"].policy).Statement :
      !contains(statement.Action, "ecs:UpdateService") && !contains(statement.Action, "iam:PassRole")
    ])
    error_message = "Planning must not grant rollout permissions."
  }
  assert {
    condition     = length(aws_iam_role.delivery) == 2 && !strcontains(aws_iam_role_policy.delivery["production"].policy, "iam:PutRolePolicy")
    error_message = "No IAM policy management for the runtime release."
  }
}

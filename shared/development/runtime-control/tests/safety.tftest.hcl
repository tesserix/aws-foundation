mock_provider "aws" {}
override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "737498657979" }
}

run "only_selected_products" {
  command = plan
  assert {
    condition     = toset(keys(aws_iam_role.runtime)) == toset(["mark8ly", "roamie", "helivanta", "homechef"])
    error_message = "Only selected dev products may have runtime controls; Co-parenting and the blog are excluded."
  }
}

run "exact_repository_and_environment_trust" {
  command = plan
  assert {
    condition = alltrue([for product, role in aws_iam_role.runtime :
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == local.products[product].subject &&
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com" &&
      (product == "roamie" ? endswith(local.products[product].subject, ":ref:refs/heads/main") : endswith(local.products[product].subject, ":environment:development-runtime")) &&
      !strcontains(local.products[product].subject, "*")
    ])
    error_message = "Trust must use the verified exact GitHub repository and execution boundary."
  }
}

run "no_shared_infrastructure_or_secret_authority" {
  command = plan
  assert {
    condition = alltrue(flatten([for policy in aws_iam_role_policy.runtime : [
      for statement in jsondecode(policy.policy).Statement : [
        for action in statement.Action : contains([
          "ssm:GetParameter", "ssm:PutParameter", "lambda:ListFunctions", "lambda:ListTags",
          "lambda:GetFunctionConcurrency", "lambda:PutFunctionConcurrency", "lambda:DeleteFunctionConcurrency",
          "ecs:DescribeServices", "ecs:UpdateService", "application-autoscaling:DescribeScalableTargets",
          "application-autoscaling:RegisterScalableTarget"
        ], action)
      ]
    ]]))
    error_message = "No RDS, networking, data deletion, deployment or credential-reading permissions may be granted."
  }
  assert {
    condition = alltrue([for product, policy in aws_iam_role_policy.runtime :
      one([for statement in jsondecode(policy.policy).Statement : statement if statement.Sid == "OwnRecoveryState"]).Resource == "arn:aws:ssm:ap-south-1:737498657979:parameter/platform/development-runtime/${product}"
    ])
    error_message = "Each role may read/write only its own non-secret recovery parameter."
  }
}

run "lambda_controls_require_own_dev_tags" {
  command = plan
  assert {
    condition = alltrue([for product, policy in aws_iam_role_policy.runtime :
      one([for statement in jsondecode(policy.policy).Statement : statement if statement.Sid == "OwnSstLambdas"]).Condition.StringEquals["aws:ResourceTag/sst:app"] == product &&
      one([for statement in jsondecode(policy.policy).Statement : statement if statement.Sid == "OwnSstLambdas"]).Condition.StringEquals["aws:ResourceTag/sst:stage"] == "development" &&
      one([for statement in jsondecode(policy.policy).Statement : statement if statement.Sid == "OwnTerraformLambdas"]).Condition.StringEquals["aws:ResourceTag/product"] == product &&
      one([for statement in jsondecode(policy.policy).Statement : statement if statement.Sid == "OwnTerraformLambdas"]).Condition.StringEquals["aws:ResourceTag/environment"] == "development"
    ])
    error_message = "Lambda mutation requires product and dev tags, as well as the product dev ARN prefix."
  }
}

run "ecs_controls_cannot_touch_other_products" {
  command = plan
  assert {
    condition = alltrue(flatten([for product, policy in aws_iam_role_policy.runtime : [
      for statement in jsondecode(policy.policy).Statement : [
        for arn in statement.Resource : startswith(arn, "arn:aws:ecs:ap-south-1:737498657979:service/${product}-development-") || arn == "arn:aws:ecs:ap-south-1:737498657979:service/homechef-development/homechef-development" && product == "homechef"
      ] if statement.Sid == "OwnEcsServices"
    ]]))
    error_message = "ECS mutation must be limited to the exact owning product's dev services."
  }
}

run "wrong_account_refused" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "838547582458" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "roamie_gateway_is_an_exact_runtime_target" {
  command = plan
  assert {
    condition = toset(one([for statement in jsondecode(aws_iam_role_policy.runtime["roamie"].policy).Statement : statement.Resource if statement.Sid == "OwnEcsServices"])) == toset([
      for name in ["Media", "ReminderWorker", "AgentGateway"] : "arn:aws:ecs:ap-south-1:737498657979:service/roamie-development-ClusterCluster-cdnsmxwn/${name}"
    ])
    error_message = "Only the three named Roamie development services may be controlled."
  }
}

run "roamie_shutdown_is_owned_by_foundation_main" {
  command = plan
  assert {
    condition     = jsondecode(aws_iam_role.runtime["roamie"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:tesserix@263674381/aws-foundation@1487723365:ref:refs/heads/main"
    error_message = "Roamie shutdown must trust only the immutable aws-foundation main branch subject."
  }
}

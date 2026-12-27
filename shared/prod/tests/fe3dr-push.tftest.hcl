mock_provider "aws" {}
mock_provider "aws" {
  alias = "us_east_1"
}

run "only_the_push_check_can_start_in_mumbai" {
  command = plan
  plan_options {
    target = [aws_iam_role_policy.fe3dr_push_smoke]
  }

  assert {
    condition = (
      aws_iam_role_policy.fe3dr_push_smoke.role == "fe3dr-vendor-release-ci" &&
      aws_iam_role_policy.fe3dr_push_smoke.name == "Fe3drPushSmoke" &&
      jsondecode(aws_iam_role_policy.fe3dr_push_smoke.policy).Statement == [
        {
          Effect   = "Allow"
          Action   = "ecs:RunTask"
          Resource = "arn:aws:ecs:ap-south-1:838547582458:task-definition/fe3dr-push-smoke:*"
          Condition = {
            ArnEquals    = { "ecs:cluster" = "arn:aws:ecs:ap-south-1:838547582458:cluster/fe3dr-production" }
            BoolIfExists = { "ecs:enable-execute-command" = "false" }
          }
        },
        {
          Effect   = "Allow"
          Action   = "ecs:DescribeTasks"
          Resource = "arn:aws:ecs:ap-south-1:838547582458:task/fe3dr-production/*"
        }
      ]
    )
    error_message = "Only the release role may launch the push diagnostic without ECS Exec and inspect task status in the Fe3dr cluster."
  }
}

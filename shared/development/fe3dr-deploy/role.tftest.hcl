mock_provider "aws" {}
run "development_only" {
  command = plan
  assert {
    condition     = aws_iam_role.deploy.name == "fe3dr-dev-deploy" && jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[1].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:tesserix/Home-Chef-App:environment:development"
    error_message = "Only the Fe3dr development workflow may federate."
  }
  assert {
    condition     = alltrue([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource == "*" ? s.Action == ["ecr:GetAuthorizationToken"] : startswith(s.Resource, "arn:aws:ecr:ap-south-1:737498657979:repository/homechef-development/") || s.Resource == "arn:aws:ecs:ap-south-1:737498657979:service/homechef-development/homechef-development"])
    error_message = "Limit permissions to the existing development resources."
  }
}

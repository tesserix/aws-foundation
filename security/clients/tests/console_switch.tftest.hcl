mock_provider "aws" {}

run "console_switch_trusts_only_the_console_server_and_touches_only_the_listed_stores" {
  command = plan
  assert {
    condition     = aws_iam_role.console_switch.name == "tesserix-console-switch"
    error_message = "The console assumes this role by name."
  }
  assert {
    condition     = jsondecode(aws_iam_role.console_switch.assume_role_policy).Statement[0].Principal.AWS == "arn:aws:iam::916521377677:root" && jsondecode(aws_iam_role.console_switch.assume_role_policy).Statement[0].Condition.ArnLike["aws:PrincipalArn"] == "arn:aws:iam::916521377677:role/tesserix-platform-production-ConsoleServerApsouth1Role-*" && length(jsondecode(aws_iam_role.console_switch.assume_role_policy).Statement) == 1
    error_message = "Only the console server role in the platform account may assume the switch role."
  }
  assert {
    condition = toset(jsondecode(aws_iam_role_policy.console_switch.policy).Statement[0].Action) == toset([
      "cloudfront-keyvaluestore:DescribeKeyValueStore",
      "cloudfront-keyvaluestore:GetKey",
      "cloudfront-keyvaluestore:PutKey",
      "cloudfront-keyvaluestore:DeleteKey",
    ])
    error_message = "The switch role only reads and writes KeyValueStore keys."
  }
  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.console_switch.policy).Statement[0].Resource) == toset(["arn:aws:cloudfront::326820228159:key-value-store/23f9aeef-dabf-4539-91f9-eb3d9344cfc4"])
    error_message = "The switch role reaches only YES Hospital's store, never a wildcard."
  }
}

run "console_switch_stops_only_tagged_lambda_spend" {
  command = plan
  assert {
    condition     = length(jsondecode(aws_iam_role_policy.console_switch.policy).Statement) == 3
    error_message = "Three statements: KeyValueStore keys, tagged Lambda concurrency, tag lookup."
  }
  assert {
    condition = toset(jsondecode(aws_iam_role_policy.console_switch.policy).Statement[1].Action) == toset([
      "lambda:GetFunctionConcurrency",
      "lambda:PutFunctionConcurrency",
      "lambda:DeleteFunctionConcurrency",
    ]) && jsondecode(aws_iam_role_policy.console_switch.policy).Statement[1].Resource == "arn:aws:lambda:ap-south-1:326820228159:function:*"
    error_message = "Only concurrency actions, only on this account's functions in ap-south-1."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.console_switch.policy).Statement[1].Condition.StringEquals["aws:ResourceTag/sst:app"] == ["yes-hospital"]
    error_message = "Only functions tagged with a listed sst:app may be stopped."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.console_switch.policy).Statement[2].Action == ["tag:GetResources"] && jsondecode(aws_iam_role_policy.console_switch.policy).Statement[2].Resource == "*"
    error_message = "The tag lookup is read-only and the API takes no resource."
  }
}

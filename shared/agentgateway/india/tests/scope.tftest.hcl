mock_provider "aws" {}

run "regional_models_only" {
  command = plan
  assert {
    condition = aws_iam_role_policy.india.role == "agentgateway-platform-vertex" && alltrue([
      for s in jsondecode(aws_iam_role_policy.india.policy).Statement :
      s.Condition.StringEquals["aws:RequestedRegion"] == "ap-south-1" &&
      alltrue([for a in s.Action : contains(["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"], a)]) &&
      alltrue([for r in s.Resource : !strcontains(r, "*") && can(regex("^arn:aws:bedrock:ap-south-[12]:", r))])
    ])
    error_message = "Only exact India Bedrock resources and invocation from Mumbai are permitted."
  }
  assert {
    condition = length(local.direct) == 32 && length(local.profiles) == 9 && alltrue([
      for s in jsondecode(aws_iam_role_policy.india.policy).Statement :
      alltrue([for r in s.Resource : !strcontains(r, "ap-south-2") || contains(
        try(s.Condition.StringEquals["bedrock:InferenceProfileArn"], []),
        "arn:aws:bedrock:ap-south-1:916521377677:inference-profile/in.${split("/", r)[1]}"
      )])
    ])
    error_message = "Hyderabad requires a reviewed India inference profile."
  }
}

mock_provider "aws" {
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::916521377677:role/agentgateway-platform-vertex" }
  }
}
override_data {
  target = data.aws_ssm_parameter.vpc
  values = { type = "String", value = "vpc-11111111111111111" }
}
override_data {
  target = data.aws_ssm_parameter.private
  values = { type = "StringList", value = "subnet-11111111111111111,subnet-22222222222222222" }
}
variables {
  clients         = { platform = "123456789012345678", development = "123456789012345679" }
  vertex_model    = "google/gemini-3.5-flash-lite"
  bedrock_model   = "openai.gpt-oss-20b-1:0"
  adapter_image   = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  public_subnets  = ["subnet-33333333333333333", "subnet-44444444444444444"]
  certificate_arn = "arn:aws:acm:ap-south-1:916521377677:certificate/11111111-1111-1111-1111-111111111111"
  ingress_cidrs   = ["192.0.2.1/32"]
}
run "private_mumbai_service" {
  command = plan
  assert {
    condition     = aws_ecs_service.solo.desired_count == 2 && !aws_ecs_service.solo.network_configuration[0].assign_public_ip && aws_lb_target_group.solo.port == 8080
    error_message = "Only the bounded front door on private tasks can be exposed."
  }
}
run "reject_cross_region_models" {
  command = plan
  variables { bedrock_model = "apac.amazon.nova-micro-v1:0" }
  expect_failures = [var.bedrock_model]
}
run "reject_cel_injection" {
  command = plan
  variables { clients = { platform = "x' || true" } }
  expect_failures = [var.clients]
}
run "deny_public_probe" {
  command = plan
  variables { ingress_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.ingress_cidrs]
}

run "regional_abuse_protection" {
  command = plan
  assert {
    condition     = aws_wafv2_web_acl.edge.scope == "REGIONAL" && length(aws_wafv2_web_acl.edge.rule) == 1
    error_message = "The HTTPS entrypoint needs a regional per-IP ceiling."
  }
}

run "deny_product_image" {
  command = plan
  variables { adapter_image = "838547582458.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  expect_failures = [var.adapter_image]
}
run "reject_shared_identity" {
  command = plan
  variables { clients = { development = "123456789012345678", production = "123456789012345678" } }
  expect_failures = [var.clients]
}
run "platform_network_contract" {
  command = plan
  assert {
    condition = (
      data.aws_ssm_parameter.vpc.name == "/platform/network/vpc-id" &&
      data.aws_ssm_parameter.private.name == "/platform/network/private-subnet-ids" &&
      aws_security_group.tasks.vpc_id == "vpc-11111111111111111" &&
      toset(aws_ecs_service.solo.network_configuration[0].subnets) == toset(["subnet-11111111111111111", "subnet-22222222222222222"])
    )
    error_message = "Resolve the platform VPC and private subnets from foundation only."
  }
}
run "private_subnets_cannot_become_public_ingress" {
  command = plan
  variables { public_subnets = ["subnet-11111111111111111", "subnet-44444444444444444"] }
  expect_failures = [aws_lb.solo]
}

mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "737498657979" } }
  mock_data "aws_region" { defaults = { region = "ap-southeast-2" } }
}
variables {
  account_id                = "737498657979"
  environment               = "development"
  vpc_id                    = "vpc-synthetic"
  subnet_ids                = ["subnet-synthetic-a", "subnet-synthetic-b"]
  caller_security_group_ids = ["sg-synthetic"]
  gateway_arn               = "arn:aws:bedrock-agentcore:ap-southeast-2:838547582458:gateway/agentgateway-production-synthetic"
}

run "endpoint_is_exact_gateway_and_named_tls_clients_only" {
  command = plan
  assert {
    condition     = aws_vpc_endpoint.gateway.vpc_endpoint_type == "Interface" && aws_vpc_endpoint.gateway.private_dns_enabled && jsondecode(aws_vpc_endpoint.gateway.policy).Statement[0].Resource == var.gateway_arn && alltrue([for r in aws_vpc_security_group_ingress_rule.caller : r.from_port == 443 && r.to_port == 443 && r.referenced_security_group_id == "sg-synthetic"])
    error_message = "No broad VPC peering, CIDR ingress or unrelated gateway access."
  }
}

run "refuse_another_account" {
  command = plan
  variables { account_id = "916521377677" }
  expect_failures = [aws_vpc_endpoint.gateway]
}

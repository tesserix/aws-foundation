mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "737498657979" }
  }
}

run "isolate_helivanta_development_zone" {
  command = plan
  assert {
    condition     = aws_route53_zone.development.name == "dev.helivanta.app" && aws_route53_zone.development.force_destroy == false && length(aws_route53_zone.development.vpc) == 0
    error_message = "Only the protected public development subdomain belongs to this stack."
  }
  assert {
    condition     = length(aws_ssm_parameter.metadata) == 2 && aws_ssm_parameter.metadata["zone-id"].name == "/platform/dns/helivanta-development/zone-id" && aws_ssm_parameter.metadata["name-servers"].name == "/platform/dns/helivanta-development/name-servers" && alltrue([for p in aws_ssm_parameter.metadata : p.type == "String"])
    error_message = "Publish only non-secret product-specific DNS metadata."
  }
}

run "reject_another_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "838547582458" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

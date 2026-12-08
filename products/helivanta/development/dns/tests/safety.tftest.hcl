mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "737498657979" } }
  mock_resource "aws_route53_zone" {
    override_during = plan
    defaults        = { name_servers = ["ns-1.awsdns-1.com", "ns-2.awsdns-2.net", "ns-3.awsdns-3.org", "ns-4.awsdns-4.co.uk"] }
  }
}
mock_provider "cloudflare" {}

run "delegate_only_helivanta_development" {
  command = plan
  assert {
    condition     = aws_route53_zone.development.name == "dev.helivanta.app"
    error_message = "Only the Helivanta development subdomain may be delegated."
  }
  assert {
    condition = length(cloudflare_dns_record.delegation) == 4 && alltrue([
      for record in cloudflare_dns_record.delegation : record.name == "dev.helivanta.app" && record.type == "NS" && !record.proxied && record.zone_id == "e76d96d83878f5121cd527d34da713d7"
    ])
    error_message = "Four unproxied NS records must delegate only dev, preserving the production tunnel."
  }
  assert {
    condition     = toset([for record in cloudflare_dns_record.delegation : record.content]) == toset(aws_route53_zone.development.name_servers)
    error_message = "Parent delegation must exactly match the allocated Route 53 nameservers."
  }
  assert {
    condition = toset([for parameter in aws_ssm_parameter.contract : parameter.name]) == toset([
      "/platform/dns/helivanta-development/name-servers", "/platform/dns/helivanta-development/zone-id"
    ])
    error_message = "Product runtime must consume foundation metadata rather than own or delete its zone."
  }
}

run "refuse_foreign_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "111111111111" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

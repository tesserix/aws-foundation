mock_provider "aws" {
  override_during = plan
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn                       = "arn:aws:acm:us-east-1:838547582458:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [{ domain_name = "agentgateway.tesserix.app", resource_record_name = "_synthetic.agentgateway.tesserix.app", resource_record_type = "CNAME", resource_record_value = "_synthetic.acm-validations.aws" }]
    }
  }
}
mock_provider "cloudflare" {}
variables { zone_id = "00000000000000000000000000000000" }

run "certificate_setup_never_takes_over_domain" {
  command = plan
  assert {
    condition     = length(cloudflare_dns_record.gateway) == 0 && aws_acm_certificate.gateway.domain_name == "agentgateway.tesserix.app" && alltrue([for record in cloudflare_dns_record.validation : !record.proxied && record.ttl == 300])
    error_message = "Certificate provisioning must leave the production DNS record untouched."
  }
}

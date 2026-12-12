locals {
  tags = {
    managed-by = "terraform", repository = "tesserix/aws-foundation", stack = "shared-agentgateway"
    service    = "agentgateway", environment = "production", consumer-scope = "multi-environment"
    owner      = "platform", cost-centre = "shared-ai", data-classification = "restricted", criticality = "tier-1"
    product    = "shared", Name = "agentgateway-production"
  }
}

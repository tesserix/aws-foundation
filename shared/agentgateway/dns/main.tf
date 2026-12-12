terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "= 6.75.0" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.12.0" }
  }
  backend "s3" {
    expected_bucket_owner = "329930151578"
    allowed_account_ids   = ["329930151578", "838547582458"]
    key                   = "shared/agentgateway/dns.tfstate"
    region                = "ap-south-1"
    use_lockfile          = true
    encrypt               = true
  }
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = ["838547582458"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = local.deployment_role_chain
    content { role_arn = assume_role.value }
  }
  default_tags { tags = {
    managed-by  = "terraform", repository = "tesserix/aws-foundation", service = "agentgateway", owner = "platform"
    environment = "production", cost-centre = "shared-ai", data-classification = "restricted", criticality = "tier-1"
    product     = "shared", Name = "agentgateway-production"
  } }
}

provider "cloudflare" {}

variable "zone_id" {
  description = "Verified Cloudflare tesserix.app zone ID. Supply the retained platform DNS credential through CLOUDFLARE_API_TOKEN, never tfvars/state."
  type        = string
  validation {
    condition     = can(regex("^[a-f0-9]{32}$", var.zone_id))
    error_message = "Supply one exact verified Cloudflare zone ID."
  }
}

variable "enable_cutover" {
  description = "NAMED DNS REPLACEMENT APPROVAL REQUIRED. Import the existing record and replace its content only after the managed endpoint is runtime-verified."
  type        = bool
  default     = false
}

variable "existing_record_id" {
  type    = string
  default = ""
}

variable "cloudfront_domain_name" {
  type    = string
  default = ""
}

resource "aws_acm_certificate" "gateway" {
  domain_name       = "agentgateway.tesserix.app"
  validation_method = "DNS"
  lifecycle { prevent_destroy = true }
}

resource "cloudflare_dns_record" "validation" {
  for_each = {
    for option in aws_acm_certificate.gateway.domain_validation_options : option.domain_name => {
      name = option.resource_record_name, type = option.resource_record_type, content = option.resource_record_value
    }
  }
  zone_id = var.zone_id
  name    = each.value.name
  type    = each.value.type
  content = each.value.content
  ttl     = 300
  proxied = false
  comment = "ACM validation; owner=platform; service=agentgateway; repository=tesserix/aws-foundation"
  tags    = ["owner:platform", "service:agentgateway", "environment:production", "cost-centre:shared-ai"]
}

resource "aws_acm_certificate_validation" "gateway" {
  certificate_arn         = aws_acm_certificate.gateway.arn
  validation_record_fqdns = [for option in aws_acm_certificate.gateway.domain_validation_options : option.resource_record_name]
  depends_on              = [cloudflare_dns_record.validation]
}

import {
  for_each = var.enable_cutover ? toset(["production"]) : toset([])
  to       = cloudflare_dns_record.gateway[each.key]
  id       = "${var.zone_id}/${var.existing_record_id}"
}

resource "cloudflare_dns_record" "gateway" {
  for_each = var.enable_cutover ? toset(["production"]) : toset([])
  zone_id  = var.zone_id
  name     = "agentgateway.tesserix.app"
  type     = "CNAME"
  content  = var.cloudfront_domain_name
  ttl      = 300
  proxied  = false
  comment  = "Shared managed model gateway; owner=platform; repository=tesserix/aws-foundation"
  tags     = ["owner:platform", "service:agentgateway", "environment:production", "cost-centre:shared-ai"]
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = can(regex("^[a-f0-9]{32}$", var.existing_record_id)) && can(regex("^[a-z0-9]+\\.cloudfront\\.net$", var.cloudfront_domain_name))
      error_message = "A cutover must import the captured existing record and target a verified CloudFront distribution."
    }
  }
}

output "certificate_arn" { value = aws_acm_certificate_validation.gateway.certificate_arn }
output "cutover_enabled" { value = var.enable_cutover }

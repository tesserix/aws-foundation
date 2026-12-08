terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "products/helivanta/development/dns.tfstate"
    region              = "ap-south-1"
    kms_key_id          = "arn:aws:kms:ap-south-1:737498657979:key/3860531c-6fda-4125-bebf-3b0f99582217"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["737498657979"]
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["737498657979"]
  default_tags {
    tags = { managed-by = "terraform", product = "helivanta", environment = "development", stack = "helivanta-development-dns" }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "Helivanta development DNS belongs only to account 737498657979."
    }
  }
}

resource "aws_route53_zone" "development" {
  name          = "dev.helivanta.app"
  comment       = "Helivanta development; delegated from the Cloudflare-owned parent"
  force_destroy = false
  depends_on    = [data.aws_caller_identity.current]
  lifecycle { prevent_destroy = true }
}

locals {
  metadata = {
    zone-id      = aws_route53_zone.development.zone_id
    name-servers = jsonencode(sort(aws_route53_zone.development.name_servers))
  }
}

resource "aws_ssm_parameter" "metadata" {
  for_each = local.metadata
  name     = "/platform/dns/helivanta-development/${each.key}"
  type     = "String"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

output "delegation_name_servers" {
  value = sort(aws_route53_zone.development.name_servers)
}

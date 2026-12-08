terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 6.28" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.12.0" }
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
    tags = { environment = "development", product = "helivanta", managed-by = "terraform", owner = "foundation" }
  }
}

provider "cloudflare" {}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "Helivanta dev DNS belongs only to the verified AWS development account."
    }
  }
}

resource "aws_route53_zone" "development" {
  name    = "dev.helivanta.app"
  comment = "Foundation-owned Helivanta development delegation; application runtime owns its service records"
  lifecycle { prevent_destroy = true }
}

resource "cloudflare_dns_record" "delegation" {
  for_each = toset(["0", "1", "2", "3"])
  zone_id  = "e76d96d83878f5121cd527d34da713d7"
  name     = "dev.helivanta.app"
  type     = "NS"
  content  = sort(aws_route53_zone.development.name_servers)[tonumber(each.key)]
  ttl      = 3600
  proxied  = false
  lifecycle { prevent_destroy = true }
}

resource "aws_ssm_parameter" "contract" {
  for_each = { zone-id = aws_route53_zone.development.zone_id, name-servers = jsonencode(aws_route53_zone.development.name_servers) }
  name     = "/platform/dns/helivanta-development/${each.key}"
  type     = "String"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

output "zone_id" { value = aws_route53_zone.development.zone_id }
output "name_servers" { value = aws_route53_zone.development.name_servers }

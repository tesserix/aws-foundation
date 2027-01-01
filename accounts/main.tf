# Baseline inside each member account. Applied from the management account,
# reaching into each account through OrganizationAccountAccessRole.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 6.28" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.12.0" }
  }
  backend "s3" {
    # terraform init -backend-config="bucket=<state_bucket>"
    key          = "accounts/terraform.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
  }
}

locals {
  github_org = "tesserix"
  # Account ids come from `terraform output` in ../org.
  account_ids = {
    prod        = "838547582458"
    platform    = "916521377677"
    development = "737498657979"
    clients     = "000000000000" # TODO(cutover): real clients account ID from ../org
  }
}

provider "aws" {
  alias  = "prod"
  region = "ap-south-1"
  assume_role { role_arn = "arn:aws:iam::${local.account_ids.prod}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "accounts" } }
}

provider "aws" {
  alias  = "platform"
  region = "ap-south-1"
  assume_role { role_arn = "arn:aws:iam::${local.account_ids.platform}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "accounts" } }
}

provider "aws" {
  alias  = "development"
  region = "ap-south-1"
  assume_role { role_arn = "arn:aws:iam::${local.account_ids.development}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "accounts" } }
}

provider "aws" {
  alias  = "clients"
  region = "ap-south-1"
  assume_role { role_arn = "arn:aws:iam::${local.account_ids.clients}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "accounts" } }
}

# Which repos may deploy where. Adding a product = add its repo name here.
module "github_prod" {
  source       = "../modules/github-deploy"
  providers    = { aws = aws.prod }
  github_org   = local.github_org
  repos        = ["mark8ly"]
  environments = ["production"]
}

# Apps Tesserix hosts for clients. Onboarding a client = add its repo here.
module "github_clients" {
  source       = "../modules/github-deploy"
  providers    = { aws = aws.clients }
  github_org   = local.github_org
  repos        = ["yes-hospital"]
  environments = ["production"]
  repository_subject_prefixes = {
    yes-hospital = "repo:tesserix@263674381/yes-hospital@1143152479"
  }
}

module "github_development" {
  source       = "../modules/github-deploy"
  providers    = { aws = aws.development }
  github_org   = local.github_org
  repos        = ["mark8ly", "kora"]
  environments = ["development"]
  repository_subject_prefixes = {
    kora = "repo:tesserix@263674381/kora@1387237581"
  }
}

module "github_platform" {
  source     = "../modules/github-deploy"
  providers  = { aws = aws.platform }
  github_org = local.github_org
  repos      = ["tesserix-cms", "tesserix-home"]
  repository_subject_prefixes = {
    tesserix-cms = "repo:tesserix@263674381/tesserix-cms@1460798578"
  }
  # tesserix-home deploys its platform SST app (staff Cognito pool, console, platform-api)
  # to stage dev, then production behind a required reviewer.
  environments = ["production", "dev"]
}

output "deploy_role_arns" {
  value = {
    prod        = module.github_prod.role_arn
    development = module.github_development.role_arn
    platform    = module.github_platform.role_arn
    clients     = module.github_clients.role_arn
  }
}

# --- Network: one VPC per account that runs workloads ---

module "network_prod" {
  source    = "../modules/network"
  providers = { aws = aws.prod }
  name      = "prod"
  cidr      = "10.10.0.0/16"
}

# Console and platform-api (tesserix-home), off GKE. 10.20 was the retired dev VPC; skip it.
module "network_platform" {
  source    = "../modules/network"
  providers = { aws = aws.platform }
  name      = "platform"
  cidr      = "10.30.0.0/16"
}

# The owner approved manual legacy dev cleanup after moving its products.
# Management state access is unavailable to the dev SSO identity; forget these
# already-retired entries on the next authorized management-state apply.
removed {
  from = module.network_development
  lifecycle { destroy = false }
}

data "aws_ssm_parameter" "shared_development_vpc" {
  provider        = aws.development
  name            = "/platform/development-next/network/vpc-id"
  with_decryption = false
}

output "networks" {
  value = {
    prod        = module.network_prod.vpc_id
    platform    = module.network_platform.vpc_id
    development = nonsensitive(data.aws_ssm_parameter.shared_development_vpc.value)
  }
}

# Public DNS for the development stage, delegated from Cloudflare's mark8ly.com zone by four NS
# records under "dev". It lives here, not in the mark8ly SST app, so tearing development down
# never changes the name servers Cloudflare points at.
resource "aws_route53_zone" "development_dns" {
  provider = aws.development
  name     = "dev.mark8ly.com"
  lifecycle { prevent_destroy = true }
}

output "development_dns_name_servers" {
  value = aws_route53_zone.development_dns.name_servers
}

# Roamie's existing production API resolves through Cloudflare's wildcard.
# A sibling dev- hostname avoids creating an empty nonterminal at that API name.
resource "aws_route53_zone" "roamie_development_dns" {
  provider = aws.development
  name     = "dev-roamie-api.tesserix.app"
  tags     = { product = "roamie", environment = "development" }
  lifecycle { prevent_destroy = true }
}

output "roamie_development_dns_name_servers" {
  value = aws_route53_zone.roamie_development_dns.name_servers
}

output "roamie_development_dns_zone_id" {
  value = aws_route53_zone.roamie_development_dns.zone_id
}

provider "cloudflare" {}

resource "cloudflare_dns_record" "roamie_development_delegation" {
  for_each = toset(["0", "1", "2", "3"])
  zone_id  = "5db381ab8d920d8f48f40b1b950beb79"
  name     = aws_route53_zone.roamie_development_dns.name
  type     = "NS"
  content  = sort(aws_route53_zone.roamie_development_dns.name_servers)[tonumber(each.key)]
  ttl      = 3600
  proxied  = false
}

# Kora development API; replaces dev-roamie-api once the kora dev stack is live.
resource "aws_route53_zone" "kora_development_dns" {
  provider = aws.development
  name     = "dev-kora-api.tesserix.app"
  tags     = { product = "kora", environment = "development" }
  lifecycle { prevent_destroy = true }
}

output "kora_development_dns_zone_id" {
  value = aws_route53_zone.kora_development_dns.zone_id
}

resource "cloudflare_dns_record" "kora_development_delegation" {
  for_each = toset(["0", "1", "2", "3"])
  zone_id  = "5db381ab8d920d8f48f40b1b950beb79"
  name     = aws_route53_zone.kora_development_dns.name
  type     = "NS"
  content  = sort(aws_route53_zone.kora_development_dns.name_servers)[tonumber(each.key)]
  ttl      = 3600
  proxied  = false
}

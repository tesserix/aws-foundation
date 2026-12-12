terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "= 6.75.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
  backend "s3" {
    key          = "shared/agentgateway/production.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
    encrypt      = true
  }
}

provider "aws" {
  region              = "ap-southeast-2"
  allowed_account_ids = ["838547582458"]
  assume_role { role_arn = "arn:aws:iam::838547582458:role/agentgateway-production-deploy" }
  default_tags { tags = local.tags }
}

provider "aws" {
  alias               = "edge"
  region              = "us-east-1"
  allowed_account_ids = ["838547582458"]
  assume_role { role_arn = "arn:aws:iam::838547582458:role/agentgateway-production-deploy" }
  default_tags { tags = local.tags }
}

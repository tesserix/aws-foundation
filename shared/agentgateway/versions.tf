terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "= 6.75.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
  backend "s3" {
    expected_bucket_owner = "329930151578"
    allowed_account_ids   = ["329930151578", "838547582458"]
    key                   = "shared/agentgateway/production.tfstate"
    region                = "ap-south-1"
    use_lockfile          = true
    encrypt               = true
  }
}

provider "aws" {
  region              = "ap-southeast-2"
  allowed_account_ids = ["838547582458"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = local.deployment_role_chain
    content { role_arn = assume_role.value }
  }
  default_tags { tags = local.tags }
}

provider "aws" {
  alias               = "edge"
  region              = "us-east-1"
  allowed_account_ids = ["838547582458"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = local.deployment_role_chain
    content { role_arn = assume_role.value }
  }
  default_tags { tags = local.tags }
}

provider "aws" {
  alias               = "foundation"
  region              = "ap-south-1"
  allowed_account_ids = ["838547582458"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = local.deployment_role_chain
    content { role_arn = assume_role.value }
  }
  default_tags { tags = local.tags }
}

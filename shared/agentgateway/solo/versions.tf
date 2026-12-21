terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.75.0" }
  }
  backend "s3" {
    expected_bucket_owner = "329930151578"
    allowed_account_ids   = ["329930151578", "916521377677"]
    key                   = "shared/agentgateway/solo-platform-mumbai.tfstate"
    region                = "ap-south-1"
    use_lockfile          = true
    encrypt               = true
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["916521377677"]
  sts_region          = "ap-south-1"
  dynamic "assume_role" {
    for_each = local.deployment_role_chain
    content { role_arn = assume_role.value }
  }
  default_tags { tags = { service = "agentgateway", environment = "production", owner = "platform", managed_by = "terraform" } }
}

terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    # terraform init -backend-config="bucket=<state_bucket>" (same bucket as ../../accounts)
    key          = "shared/platform/terraform.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
  }
}

locals {
  platform_account_id = "916521377677"
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = [local.platform_account_id]
  assume_role { role_arn = "arn:aws:iam::${local.platform_account_id}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "shared-platform", environment = "production" } }
}

# CloudFront web ACLs can only be created through us-east-1 (CloudFront is global). Only the
# ACL lives there; logging stays off so no request data is stored outside Mumbai.
provider "aws" {
  alias               = "us_east_1"
  region              = "us-east-1"
  allowed_account_ids = [local.platform_account_id]
  assume_role { role_arn = "arn:aws:iam::${local.platform_account_id}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "shared-platform", environment = "production" } }
}

variable "waf_block" {
  description = "false: every WAF rule only counts (start here, read sampled requests). true: rules block."
  type        = bool
  default     = false
}

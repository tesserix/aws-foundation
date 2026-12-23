terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    # terraform init -backend-config="bucket=<state_bucket>" (same bucket as ../../accounts)
    key          = "shared/development/fe3dr-deploy.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
  }
}

locals {
  dev_account_id = "737498657979"
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = [local.dev_account_id]
  assume_role { role_arn = "arn:aws:iam::${local.dev_account_id}:role/OrganizationAccountAccessRole" }
  default_tags { tags = { managed-by = "terraform", stack = "fe3dr-deploy", environment = "development" } }
}

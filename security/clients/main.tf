terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    key          = "security/clients/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["000000000000"] # TODO(cutover): real clients account ID
  default_tags {
    tags = { managed-by = "terraform", stack = "account-security", environment = "clients" }
  }
}

module "account_security" {
  source = "../../modules/free-account-security"
}

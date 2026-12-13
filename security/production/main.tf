terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    key          = "security/production/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["838547582458"]
  default_tags {
    tags = { managed-by = "terraform", stack = "account-security", environment = "production" }
  }
}

module "account_security" {
  source           = "../../modules/account-security"
  alert_recipients = var.alert_recipients
}

variable "alert_recipients" {
  type      = list(string)
  sensitive = true
}

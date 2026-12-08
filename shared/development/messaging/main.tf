terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "platform/development/messaging.tfstate"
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
    tags = { managed-by = "terraform", stack = "shared-development-messaging" }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "The shared dev messaging contract belongs only to account 737498657979."
    }
  }
}


resource "aws_secretsmanager_secret" "resend" {
  name                    = "/shared/development/resend/api-key"
  description             = "Existing shared Resend sending credential copied from OpenBao; value managed outside Terraform"
  recovery_window_in_days = 30
  lifecycle { prevent_destroy = true }
}

resource "aws_ssm_parameter" "resend_arn" {
  name  = "/platform/development/messaging/resend-api-key-arn"
  type  = "String"
  value = aws_secretsmanager_secret.resend.arn
  lifecycle { prevent_destroy = true }
}

output "resend_secret_arn" { value = aws_secretsmanager_secret.resend.arn }

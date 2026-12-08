terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws      = { source = "hashicorp/aws", version = "~> 6.28" }
    external = { source = "hashicorp/external", version = "~> 2.3" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "platform/development/postgres.tfstate"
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
    tags = { managed-by = "terraform", stack = "shared-development-postgres" }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "The shared development RDS belongs only to account 737498657979."
    }
  }
}

locals {
  legacy_tags = { "sst:app" = "mark8ly", "sst:stage" = "development" }
}

resource "aws_secretsmanager_secret" "master" {
  name                    = "mark8ly-development-DbProxySecret-btrtwbxf"
  recovery_window_in_days = 30
  tags                    = local.legacy_tags
  lifecycle { prevent_destroy = true }
}

resource "aws_db_snapshot" "final" {
  db_instance_identifier = "development-dbinstance"
  db_snapshot_identifier = "development-mark8ly-final-20261208-091721"
  tags = {
    purpose            = "legacy-mark8ly-recovery"
    source-resource-id = "db-INTIDZYQMZQ65HSYHGPVRMOYII"
  }
  lifecycle { prevent_destroy = true }
}

import {
  to = aws_db_snapshot.final
  id = "development-mark8ly-final-20261208-091721"
}

output "retained_recovery" {
  value = {
    snapshot          = aws_db_snapshot.final.id
    master_secret_arn = aws_secretsmanager_secret.master.arn
    required_kms_key  = "d5896e6c-7fa7-4b2f-98b9-623987559fc9"
  }
}

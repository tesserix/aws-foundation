terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "platform/development/postgres-contract.tfstate"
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
    tags = { managed-by = "terraform", stack = "shared-development-postgres-contract" }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "The shared dev database contract belongs only to account 737498657979."
    }
  }
}

data "aws_db_instances" "shared" {
  filter {
    name   = "dbi-resource-id"
    values = ["db-3JVMXNZ43HN2PRVLUOVJWQSAQU"]
  }
}

data "aws_db_instance" "shared" {
  db_instance_identifier = one(data.aws_db_instances.shared.instance_identifiers)
  lifecycle {
    postcondition {
      condition     = self.resource_id == "db-3JVMXNZ43HN2PRVLUOVJWQSAQU" && self.storage_encrypted && !self.publicly_accessible && length(self.vpc_security_groups) == 1 && contains(self.vpc_security_groups, nonsensitive(data.aws_ssm_parameter.next["postgres/security-group-id"].value))
      error_message = "The shared dev RDS must be the verified, private, encrypted existing instance."
    }
  }
}

locals {
  metadata = {
    instance-id       = data.aws_db_instance.shared.db_instance_identifier
    endpoint          = data.aws_db_instance.shared.address
    port              = tostring(data.aws_db_instance.shared.port)
    resource-id       = data.aws_db_instance.shared.resource_id
    security-group-id = nonsensitive(data.aws_ssm_parameter.next["postgres/security-group-id"].value)
    admin-secret-arn  = nonsensitive(data.aws_ssm_parameter.next["postgres/admin-secret-arn"].value)
    connection-budget = nonsensitive(data.aws_ssm_parameter.next["postgres/connection-budget"].value)
  }
}

resource "aws_ssm_parameter" "metadata" {
  for_each = local.metadata
  name     = "/platform/postgres/${each.key}"
  type     = "String"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

locals {
  next_fields = toset([
    "network/vpc-id", "network/private-subnet-ids", "network/public-subnet-ids",
    "postgres/security-group-id", "postgres/admin-secret-arn", "postgres/connection-budget",
    "postgres/clients/mark8ly/security-group-id", "postgres/clients/roamie/security-group-id", "postgres/clients/helivanta/security-group-id",
  ])
  network = {
    for key in ["vpc-id", "private-subnet-ids", "public-subnet-ids"] : key => nonsensitive(data.aws_ssm_parameter.next["network/${key}"].value)
  }
  clients = toset(["mark8ly", "roamie", "helivanta"])
}

data "aws_ssm_parameter" "next" {
  for_each        = local.next_fields
  name            = "/platform/development-next/${each.key}"
  with_decryption = false
  lifecycle {
    postcondition {
      condition     = contains(["String", "StringList"], self.type)
      error_message = "The public development contract may contain metadata only."
    }
  }
}

data "aws_security_group" "shared" {
  id = nonsensitive(data.aws_ssm_parameter.next["postgres/security-group-id"].value)
  lifecycle {
    postcondition {
      condition     = self.vpc_id == "vpc-0bdd0f13b1cb22fdd" && nonsensitive(data.aws_ssm_parameter.next["network/vpc-id"].value) == self.vpc_id
      error_message = "The canonical contract must use the verified shared development VPC."
    }
  }
}

resource "aws_ssm_parameter" "network" {
  for_each = local.network
  name     = "/platform/network/${each.key}"
  type     = each.key == "vpc-id" ? "String" : "StringList"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

resource "aws_ssm_parameter" "client" {
  for_each = local.clients
  name     = "/platform/postgres/clients/${each.key}/security-group-id"
  type     = "String"
  value    = nonsensitive(data.aws_ssm_parameter.next["postgres/clients/${each.key}/security-group-id"].value)
  lifecycle { prevent_destroy = true }
}

import {
  to = aws_ssm_parameter.network["vpc-id"]
  id = "/platform/network/vpc-id"
}
import {
  to = aws_ssm_parameter.network["private-subnet-ids"]
  id = "/platform/network/private-subnet-ids"
}

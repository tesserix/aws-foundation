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
    values = ["db-INTIDZYQMZQ65HSYHGPVRMOYII"]
  }
}

data "aws_db_instance" "shared" {
  db_instance_identifier = one(data.aws_db_instances.shared.instance_identifiers)
  lifecycle {
    postcondition {
      condition     = self.resource_id == "db-INTIDZYQMZQ65HSYHGPVRMOYII" && self.storage_encrypted && !self.publicly_accessible && length(self.vpc_security_groups) == 1 && contains(self.vpc_security_groups, "sg-03269522663f1e0c4")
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
    security-group-id = "sg-03269522663f1e0c4"
  }
}

resource "aws_ssm_parameter" "metadata" {
  for_each = local.metadata
  name     = "/platform/postgres/${each.key}"
  type     = "String"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

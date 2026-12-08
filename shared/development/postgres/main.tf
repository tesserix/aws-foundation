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

data "aws_db_instances" "shared" {
  filter {
    name   = "dbi-resource-id"
    values = ["db-INTIDZYQMZQ65HSYHGPVRMOYII"]
  }
}

data "aws_db_instance" "existing" {
  db_instance_identifier = one(data.aws_db_instances.shared.instance_identifiers)
  lifecycle {
    postcondition {
      condition     = self.resource_id == "db-INTIDZYQMZQ65HSYHGPVRMOYII" && self.storage_encrypted && !self.publicly_accessible
      error_message = "Adopt only the verified existing, encrypted, private shared dev instance."
    }
  }
}

data "external" "ownership" {
  program = ["bash", "${path.module}/ownership.sh"]
}

resource "terraform_data" "ownership_gate" {
  input = "db-INTIDZYQMZQ65HSYHGPVRMOYII"
  lifecycle {
    precondition {
      condition     = data.external.ownership.result.released == "true"
      error_message = "SST still owns a shared database dependency, or the read-only reference is missing. Complete the reviewed handoff before Terraform adoption."
    }
  }
}

locals {
  legacy_tags        = { "sst:app" = "mark8ly", "sst:stage" = "development" }
  storage_kms_key_id = "arn:aws:kms:ap-south-1:737498657979:key/d5896e6c-7fa7-4b2f-98b9-623987559fc9"
}

resource "aws_db_subnet_group" "shared" {
  name        = "mark8ly-development-dbsubnetgroup-fzunubcz"
  description = "Managed by Pulumi"
  subnet_ids  = ["subnet-03a68c75a82d929e1", "subnet-0366cf6d9a893f3f9"]
  tags        = local.legacy_tags
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

resource "aws_db_parameter_group" "shared" {
  name        = "mark8ly-development-dbparametergroup-huaanwod"
  family      = "postgres17"
  description = "Managed by Pulumi"
  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "immediate"
  }
  parameter {
    name         = "rds.logical_replication"
    value        = "1"
    apply_method = "pending-reboot"
  }
  tags = local.legacy_tags
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

resource "aws_security_group" "database" {
  name        = "Db-d871099"
  description = "mark8ly Postgres"
  vpc_id      = "vpc-00fc458c02b82ce74"
  ingress {
    protocol         = "tcp"
    from_port        = 5432
    to_port          = 5432
    cidr_blocks      = []
    ipv6_cidr_blocks = []
    prefix_list_ids  = []
    self             = false
    security_groups  = ["sg-091cd627885432c8f", "sg-053106545d40da509", "sg-0b901852f095d6eda", aws_security_group.roamie.id]
  }
  egress = []
  tags   = local.legacy_tags
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

resource "aws_security_group" "roamie" {
  name        = "development-roamie-runtime"
  description = "Roamie development Lambda and Fargate"
  vpc_id      = "vpc-00fc458c02b82ce74"
  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { product = "roamie" }
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

resource "aws_ssm_parameter" "roamie_security_group" {
  name  = "/platform/postgres/clients/roamie/security-group-id"
  type  = "String"
  value = aws_security_group.roamie.id
  lifecycle { prevent_destroy = true }
}

resource "aws_secretsmanager_secret" "master" {
  name                    = "mark8ly-development-DbProxySecret-btrtwbxf"
  recovery_window_in_days = 30
  tags                    = local.legacy_tags
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

resource "aws_db_instance" "shared" {
  identifier                            = "development-dbinstance"
  engine                                = "postgres"
  engine_version                        = data.aws_db_instance.existing.engine_version
  instance_class                        = "db.t4g.micro"
  allocated_storage                     = 20
  max_allocated_storage                 = 20
  storage_type                          = "gp3"
  storage_encrypted                     = true
  kms_key_id                            = local.storage_kms_key_id
  db_name                               = "mark8ly_marketplace_api"
  username                              = "postgres"
  manage_master_user_password           = false
  iam_database_authentication_enabled   = false
  publicly_accessible                   = false
  multi_az                              = false
  db_subnet_group_name                  = aws_db_subnet_group.shared.name
  parameter_group_name                  = aws_db_parameter_group.shared.name
  vpc_security_group_ids                = [aws_security_group.database.id]
  backup_retention_period               = 7
  auto_minor_version_upgrade            = false
  performance_insights_enabled          = true
  performance_insights_kms_key_id       = local.storage_kms_key_id
  performance_insights_retention_period = 7
  allow_major_version_upgrade           = false
  apply_immediately                     = true
  deletion_protection                   = false
  skip_final_snapshot                   = false
  final_snapshot_identifier             = "development-mark8ly-retired-20261208"
  copy_tags_to_snapshot                 = true
  tags = merge(local.legacy_tags, {
    Name                    = "development-dbinstance"
    product                 = "shared"
    "sst:component-version" = "2"
    "sst:lookup:password"   = aws_secretsmanager_secret.master.arn
  })
  lifecycle { prevent_destroy = true }
  depends_on = [terraform_data.ownership_gate]
}

import {
  to = aws_db_instance.shared
  id = one(data.aws_db_instances.shared.instance_identifiers)
}
import {
  to = aws_db_subnet_group.shared
  id = "mark8ly-development-dbsubnetgroup-fzunubcz"
}
import {
  to = aws_db_parameter_group.shared
  id = "mark8ly-development-dbparametergroup-huaanwod"
}
import {
  to = aws_security_group.database
  id = "sg-03269522663f1e0c4"
}
import {
  to = aws_secretsmanager_secret.master
  id = "arn:aws:secretsmanager:ap-south-1:737498657979:secret:mark8ly-development-DbProxySecret-btrtwbxf-2Hm0YD"
}

locals {
  prefix   = "/platform/development-next"
  products = toset(["mark8ly", "roamie", "kora", "helivanta"])
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "The parallel stack belongs only to the development account."
    }
  }
}

# The bootstrapping snapshot has expired. Never recreate this shared database
# from an empty cluster or allow a different instance to take its place.
data "aws_db_instance" "existing" {
  db_instance_identifier = "development-shared-postgres"
  lifecycle {
    postcondition {
      condition     = self.resource_id == "db-3JVMXNZ43HN2PRVLUOVJWQSAQU" && self.storage_encrypted && !self.publicly_accessible
      error_message = "Expected the original private, encrypted shared development instance."
    }
  }
}

module "network" {
  source             = "../../../modules/network"
  name               = "development-shared"
  cidr               = "10.40.0.0/16"
  parameter_prefix   = "${local.prefix}/network"
  availability_zones = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

resource "aws_ssm_parameter" "public_subnets" {
  name  = "${local.prefix}/network/public-subnet-ids"
  type  = "StringList"
  value = join(",", module.network.public_subnet_ids)
  lifecycle { prevent_destroy = true }
}

resource "aws_security_group" "client" {
  for_each    = local.products
  name        = "development-shared-${each.key}"
  description = "${each.key} development clients on the parallel shared network"
  vpc_id      = module.network.vpc_id
  dynamic "ingress" {
    for_each = each.key == "mark8ly" ? [8087] : []
    content {
      protocol  = "tcp"
      from_port = ingress.value
      to_port   = ingress.value
      self      = true
    }
  }
  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { product = each.key }
  lifecycle { prevent_destroy = true }
}

resource "aws_security_group" "database" {
  name        = "development-shared-postgres"
  description = "Shared dev Postgres, approved product clients and SSM administration"
  vpc_id      = module.network.vpc_id
  ingress {
    protocol        = "tcp"
    from_port       = 5432
    to_port         = 5432
    security_groups = concat([module.network.nat_security_group_id], [for product in sort(tolist(local.products)) : aws_security_group.client[product].id])
  }
  egress = []
  lifecycle { prevent_destroy = true }
}

resource "aws_db_subnet_group" "shared" {
  name       = "development-shared-postgres"
  subnet_ids = module.network.private_subnet_ids
  lifecycle { prevent_destroy = true }
}

resource "aws_db_parameter_group" "shared" {
  name   = "development-shared-postgres17"
  family = "postgres17"
  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }
  parameter {
    name         = "rds.logical_replication"
    value        = "1"
    apply_method = "pending-reboot"
  }
  lifecycle { prevent_destroy = true }
}

resource "aws_db_instance" "shared" {
  identifier                  = "development-shared-postgres"
  engine                      = "postgres"
  engine_version              = "17.9"
  port                        = 5432
  instance_class              = "db.t4g.micro"
  availability_zone           = "ap-south-1c"
  allocated_storage           = 20
  max_allocated_storage       = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  kms_key_id                  = "arn:aws:kms:ap-south-1:737498657979:key/d5896e6c-7fa7-4b2f-98b9-623987559fc9"
  manage_master_user_password = true
  publicly_accessible         = false
  multi_az                    = false
  db_subnet_group_name        = aws_db_subnet_group.shared.name
  parameter_group_name        = aws_db_parameter_group.shared.name
  vpc_security_group_ids      = [aws_security_group.database.id]
  backup_retention_period     = 7
  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  deletion_protection         = true
  skip_final_snapshot         = false
  delete_automated_backups    = false
  final_snapshot_identifier   = "development-shared-postgres-final"
  copy_tags_to_snapshot       = true
  tags                        = { Name = "development-shared-postgres", product = "shared" }
  lifecycle {
    prevent_destroy = true
    # AWS maintains minor patches after the verified snapshot establishes the initial version.
    ignore_changes = [engine_version, snapshot_identifier]
  }
}

locals {
  postgres = {
    instance-id       = aws_db_instance.shared.identifier
    endpoint          = aws_db_instance.shared.address
    port              = tostring(aws_db_instance.shared.port)
    resource-id       = aws_db_instance.shared.resource_id
    security-group-id = aws_security_group.database.id
    admin-secret-arn  = aws_db_instance.shared.master_user_secret[0].secret_arn
    connection-budget = jsonencode({ mark8ly = 20, roamie = 8, kora = 8, helivanta = 8 })
  }
}

resource "aws_ssm_parameter" "postgres" {
  for_each = local.postgres
  name     = "${local.prefix}/postgres/${each.key}"
  type     = "String"
  value    = each.value
  lifecycle { prevent_destroy = true }
}

resource "aws_ssm_parameter" "client" {
  for_each = local.products
  name     = "${local.prefix}/postgres/clients/${each.key}/security-group-id"
  type     = "String"
  value    = aws_security_group.client[each.key].id
  lifecycle { prevent_destroy = true }
}

output "target" {
  value = {
    vpc_id              = module.network.vpc_id
    instance_identifier = aws_db_instance.shared.identifier
    instance_resource   = aws_db_instance.shared.resource_id
    endpoint            = aws_db_instance.shared.address
    metadata_prefix     = local.prefix
  }
}

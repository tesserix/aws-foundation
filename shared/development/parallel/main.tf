locals {
  prefix   = "/platform/development-next"
  products = toset(["mark8ly", "roamie", "helivanta"])
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "The parallel stack belongs only to the development account."
    }
  }
}

data "external" "provenance" {
  program = ["bash", "${path.module}/snapshot-provenance.sh"]
  query   = { snapshot_id = var.seed_snapshot_identifier }
}

data "aws_db_snapshot" "seed" {
  db_snapshot_identifier = var.seed_snapshot_identifier
  snapshot_type          = "manual"
  include_public         = false
  include_shared         = false
  lifecycle {
    postcondition {
      condition     = data.external.provenance.result.verified == "true" && self.status == "available" && self.encrypted && self.engine == "postgres" && self.port == 5432 && self.engine_version == "17.9" && self.vpc_id == "vpc-00fc458c02b82ce74" && lookup(self.tags, "source-resource-id", "") == "db-INTIDZYQMZQ65HSYHGPVRMOYII" && startswith(self.db_snapshot_arn, "arn:aws:rds:ap-south-1:737498657979:snapshot:development-shared-seed-")
      error_message = "Use an available encrypted manual snapshot of the exact retained dev source."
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
  snapshot_identifier         = data.aws_db_snapshot.seed.db_snapshot_arn
  engine                      = "postgres"
  engine_version              = data.aws_db_snapshot.seed.engine_version
  port                        = 5432
  instance_class              = "db.t4g.micro"
  availability_zone           = "ap-south-1c"
  allocated_storage           = data.aws_db_snapshot.seed.allocated_storage
  max_allocated_storage       = data.aws_db_snapshot.seed.allocated_storage
  storage_type                = "gp3"
  storage_encrypted           = true
  kms_key_id                  = data.aws_db_snapshot.seed.kms_key_id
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
    ignore_changes = [engine_version]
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
    connection-budget = jsonencode({ mark8ly = 20, roamie = 8, helivanta = 8 })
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

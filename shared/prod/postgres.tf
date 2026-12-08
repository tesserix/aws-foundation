# Production Postgres for mark8ly, owned here from day one so the product's SST stack only
# references it (no state handoff like development needed). Same settings and SSM contract as
# ../development/parallel, so mark8ly reads one set of field names on every stage.
#
# shortcut: one instance on /platform/postgres. When kora and roamie reach prod they get a second
# instance with its own prefix (mark8ly keeps its own instance; decided 2026-12-08).

locals {
  prefix   = "/platform/postgres"
  products = toset(["mark8ly"])
}

data "aws_ssm_parameter" "vpc_id" {
  name = "/platform/network/vpc-id" # from ../../accounts module.network_prod
}

data "aws_ssm_parameter" "private_subnet_ids" {
  name = "/platform/network/private-subnet-ids"
}

# The NAT instance doubles as the SSM port-forward into RDS (docs/migration/02-target-patterns.md).
data "aws_security_group" "nat" {
  vpc_id = data.aws_ssm_parameter.vpc_id.value
  name   = "prod-nat"
}

resource "aws_security_group" "client" {
  for_each    = local.products
  name        = "prod-postgres-client-${each.key}"
  description = "${each.key} production clients of the shared Postgres"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value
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
  name        = "prod-postgres"
  description = "Production Postgres: named product clients and SSM administration only"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value
  ingress {
    protocol        = "tcp"
    from_port       = 5432
    to_port         = 5432
    security_groups = concat([data.aws_security_group.nat.id], [for p in sort(tolist(local.products)) : aws_security_group.client[p].id])
  }
  egress = []
  lifecycle { prevent_destroy = true }
}

resource "aws_db_subnet_group" "prod" {
  name       = "prod-postgres"
  subnet_ids = split(",", data.aws_ssm_parameter.private_subnet_ids.value)
  lifecycle { prevent_destroy = true }
}

resource "aws_db_parameter_group" "prod" {
  name   = "prod-postgres17"
  family = "postgres17"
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
  lifecycle { prevent_destroy = true }
}

resource "aws_db_instance" "prod" {
  identifier                  = "prod-postgres"
  engine                      = "postgres"
  engine_version              = "17"
  port                        = 5432
  instance_class              = "db.t4g.small"
  allocated_storage           = 20
  max_allocated_storage       = 100
  storage_type                = "gp3"
  storage_encrypted           = true
  username                    = "postgres" # required for a new instance; same as development
  manage_master_user_password = true       # master = migration/bootstrap user only; apps get their own roles
  publicly_accessible         = false
  multi_az                    = false # turn on when mark8ly needs AZ failover (~2x instance cost)
  db_subnet_group_name        = aws_db_subnet_group.prod.name
  parameter_group_name        = aws_db_parameter_group.prod.name
  vpc_security_group_ids      = [aws_security_group.database.id]
  backup_retention_period     = 14
  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  deletion_protection         = true
  skip_final_snapshot         = false
  delete_automated_backups    = false
  final_snapshot_identifier   = "prod-postgres-final"
  copy_tags_to_snapshot       = true
  tags                        = { Name = "prod-postgres", product = "shared" }
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [engine_version] # AWS applies minor patches
  }
}

locals {
  postgres = {
    instance-id       = aws_db_instance.prod.identifier
    endpoint          = aws_db_instance.prod.address
    port              = tostring(aws_db_instance.prod.port)
    resource-id       = aws_db_instance.prod.resource_id
    security-group-id = aws_security_group.database.id
    admin-secret-arn  = aws_db_instance.prod.master_user_secret[0].secret_arn
    connection-budget = jsonencode({ mark8ly = 20 }) # dev's tested budget; raise after measuring prod
  }
}

resource "aws_ssm_parameter" "postgres" {
  for_each = local.postgres
  name     = "${local.prefix}/${each.key}"
  type     = "String"
  value    = each.value
}

resource "aws_ssm_parameter" "client" {
  for_each = local.products
  name     = "${local.prefix}/clients/${each.key}/security-group-id"
  type     = "String"
  value    = aws_security_group.client[each.key].id
}

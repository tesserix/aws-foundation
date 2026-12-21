# Postgres for the tesserix platform stack (console, platform-api) in the platform account,
# replacing the GKE CNPG `tesserix-postgres` (tesserix_admin, questionnaires). Same settings and
# SSM contract as ../prod, so the platform stack reads the same field names.
#
# shortcut: db.t4g.micro single-AZ; staff-only traffic. Move to t4g.small if CPU credits run out.

locals {
  prefix   = "/platform/postgres"
  products = toset(["tesserix", "cms", "agentic-registry", "agentgateway"]) # cms: tesserix-cms (Payload) on its own database
}

data "aws_ssm_parameter" "vpc_id" {
  name = "/platform/network/vpc-id" # from ../../accounts module.network_platform
}

data "aws_ssm_parameter" "private_subnet_ids" {
  name = "/platform/network/private-subnet-ids"
}

# The NAT instance doubles as the SSM port-forward into RDS (docs/migration/02-target-patterns.md).
data "aws_security_group" "nat" {
  vpc_id = data.aws_ssm_parameter.vpc_id.value
  name   = "platform-nat"
}

resource "aws_security_group" "client" {
  for_each    = local.products
  name        = "platform-postgres-client-${each.key}"
  description = "${each.key} clients of the platform Postgres"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value
  egress {
    protocol    = contains(["agentic-registry", "agentgateway"], each.key) ? "tcp" : "-1"
    from_port   = contains(["agentic-registry", "agentgateway"], each.key) ? 5432 : 0
    to_port     = contains(["agentic-registry", "agentgateway"], each.key) ? 5432 : 0
    cidr_blocks = contains(["agentic-registry", "agentgateway"], each.key) ? ["10.30.10.0/24", "10.30.11.0/24"] : ["0.0.0.0/0"]
  }
  tags = { product = each.key }
  lifecycle { prevent_destroy = true }
}

resource "aws_security_group" "database" {
  name        = "platform-postgres"
  description = "Platform Postgres: named product clients and SSM administration only"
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

resource "aws_db_subnet_group" "platform" {
  name       = "platform-postgres"
  subnet_ids = split(",", data.aws_ssm_parameter.private_subnet_ids.value)
  lifecycle { prevent_destroy = true }
}

resource "aws_db_parameter_group" "platform" {
  name   = "platform-postgres17"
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

resource "aws_db_instance" "platform" {
  identifier                  = "platform-postgres"
  engine                      = "postgres"
  engine_version              = "17"
  port                        = 5432
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  max_allocated_storage       = 100
  storage_type                = "gp3"
  storage_encrypted           = true
  username                    = "postgres" # required for a new instance; same as development
  manage_master_user_password = true       # master = migration/bootstrap user only; apps get their own roles
  publicly_accessible         = false
  multi_az                    = false # turn on if the console needs AZ failover (~2x instance cost)
  db_subnet_group_name        = aws_db_subnet_group.platform.name
  parameter_group_name        = aws_db_parameter_group.platform.name
  vpc_security_group_ids      = [aws_security_group.database.id]
  backup_retention_period     = 14
  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  deletion_protection         = true
  skip_final_snapshot         = false
  delete_automated_backups    = false
  final_snapshot_identifier   = "platform-postgres-final"
  copy_tags_to_snapshot       = true
  tags                        = { Name = "platform-postgres", product = "shared" }
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [engine_version] # AWS applies minor patches
  }
}

locals {
  postgres = {
    instance-id       = aws_db_instance.platform.identifier
    endpoint          = aws_db_instance.platform.address
    port              = tostring(aws_db_instance.platform.port)
    resource-id       = aws_db_instance.platform.resource_id
    security-group-id = aws_security_group.database.id
    admin-secret-arn  = aws_db_instance.platform.master_user_secret[0].secret_arn
    connection-budget = jsonencode({ tesserix = 20, cms = 10, agentic-registry = 6, agentgateway = 6 }) # db.t4g.micro allows ~80; raise after measuring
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

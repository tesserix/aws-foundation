# One foundation VPC shared by its product environment. Public subnets hold only the NAT
# instance; apps (Lambda, RDS) live in private subnets. No NAT Gateway (~US$40/month):
# a fck-nat t4g.nano in an auto-healing group of one does the same job for ~US$7-8.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
}

variable "name" {
  type = string
}

variable "cidr" {
  description = "A /16 that doesn't overlap the other accounts' VPCs"
  type        = string
}

variable "parameter_prefix" {
  description = "Non-secret metadata namespace; parallel networks must use a distinct prefix"
  type        = string
  default     = "/platform/network"
  validation {
    condition     = can(regex("^/platform(/[a-z0-9-]+)+$", var.parameter_prefix))
    error_message = "Use an explicit platform metadata namespace without a trailing slash."
  }
}

variable "availability_zones" {
  description = "Ordered Mumbai zones; append capacity zones without reordering existing subnets"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
  validation {
    condition     = length(var.availability_zones) >= 2 && length(distinct(var.availability_zones)) == length(var.availability_zones) && alltrue([for az in var.availability_zones : can(regex("^ap-south-1[a-z]$", az))])
    error_message = "Choose at least two distinct Mumbai availability zones."
  }
}

locals {
  azs = var.availability_zones
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  name = var.name
  cidr = var.cidr
  azs  = local.azs

  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.cidr, 8, i)]
  private_subnets = [for i, _ in local.azs : cidrsubnet(var.cidr, 8, 10 + i)]

  enable_nat_gateway   = false
  enable_dns_hostnames = true
  enable_dns_support   = true

  # No flow logs, no default-SG rules: the module default SG denies everything.
  manage_default_security_group = true
}

module "nat" {
  source  = "RaJiska/fck-nat/aws"
  version = "~> 1.6"

  name      = "${var.name}-nat"
  vpc_id    = module.vpc.vpc_id
  subnet_id = module.vpc.public_subnets[0]

  instance_type        = "t4g.nano"
  credit_specification = "standard" # never bill for burst credits
  ha_mode              = true       # auto-scaling group of one: replaced if it dies

  update_route_tables = true
  route_tables_ids    = { for i, id in module.vpc.private_route_table_ids : "private-${i}" => id }
}

# S3 traffic from private subnets goes direct, free, instead of through the NAT.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.ap-south-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc.private_route_table_ids
}

# Apps look the network up here instead of hard-coding ids.
resource "aws_ssm_parameter" "vpc_id" {
  name  = "${var.parameter_prefix}/vpc-id"
  type  = "String"
  value = module.vpc.vpc_id
}

resource "aws_ssm_parameter" "private_subnet_ids" {
  name  = "${var.parameter_prefix}/private-subnet-ids"
  type  = "StringList"
  value = join(",", module.vpc.private_subnets)
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "public_subnet_ids" {
  value = module.vpc.public_subnets
}

output "nat_security_group_id" {
  value = module.nat.security_group_id
}

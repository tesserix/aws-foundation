# Separate Roamie compute from Mark8ly and the RDS subnet group.
locals {
  roamie_subnets = {
    ap-south-1a = "10.10.20.0/26"
    ap-south-1b = "10.10.20.64/26"
  }
}

data "aws_route_table" "roamie_private" {
  for_each = local.roamie_subnets
  vpc_id   = data.aws_ssm_parameter.vpc_id.value
  tags     = { Name = "prod-private-${each.key}" }
  lifecycle {
    postcondition {
      condition     = alltrue([for route in self.routes : !startswith(coalesce(route.gateway_id, "none"), "igw-")])
      error_message = "Roamie workloads must never use an Internet Gateway route."
    }
  }
}

resource "aws_subnet" "roamie" {
  for_each                = local.roamie_subnets
  vpc_id                  = data.aws_ssm_parameter.vpc_id.value
  cidr_block              = each.value
  availability_zone       = each.key
  map_public_ip_on_launch = false
  tags                    = { Name = "prod-roamie-${each.key}", product = "roamie" }
}

resource "aws_route_table_association" "roamie" {
  for_each       = local.roamie_subnets
  subnet_id      = aws_subnet.roamie[each.key].id
  route_table_id = data.aws_route_table.roamie_private[each.key].id
}

resource "aws_ssm_parameter" "roamie_subnets" {
  name       = "/platform/network/clients/roamie/private-subnet-ids"
  type       = "String"
  value      = join(",", [for subnet in aws_subnet.roamie : subnet.id])
  depends_on = [aws_route_table_association.roamie]
}

resource "aws_vpc_security_group_egress_rule" "roamie_db" {
  security_group_id            = aws_security_group.client["roamie"].id
  referenced_security_group_id = aws_security_group.database.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

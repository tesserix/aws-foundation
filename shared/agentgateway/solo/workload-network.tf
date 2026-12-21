# Match the Platform blog pattern. Reuse the private route in each AZ.
data "aws_subnet" "parent" {
  for_each = local.private_subnets
  id       = each.key
  vpc_id   = local.vpc_id
}
data "aws_route_table" "private" {
  for_each  = local.private_subnets
  subnet_id = each.key
  vpc_id    = local.vpc_id
  lifecycle {
    postcondition {
      condition     = alltrue([for route in self.routes : !startswith(coalesce(route.gateway_id, "none"), "igw-")])
      error_message = "Workload routes must never use a direct Internet gateway."
    }
  }
}
locals {
  parents_by_az = { for id, subnet in data.aws_subnet.parent : subnet.availability_zone => id }
  workload_ranges = merge({
    gateway_a = { az = "ap-south-1a", cidr = "10.30.30.0/26" }
    gateway_b = { az = "ap-south-1b", cidr = "10.30.31.0/26" }
    }, var.registry == null ? {} : {
    registry_a = { az = "ap-south-1a", cidr = "10.30.32.0/26" }
    registry_b = { az = "ap-south-1b", cidr = "10.30.33.0/26" }
  })
}
resource "aws_subnet" "workload" {
  for_each                = local.workload_ranges
  vpc_id                  = local.vpc_id
  availability_zone       = each.value.az
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = false
  tags                    = { Name = "platform-private-${each.key}" }
}
resource "aws_route_table_association" "workload" {
  for_each       = local.workload_ranges
  subnet_id      = aws_subnet.workload[each.key].id
  route_table_id = data.aws_route_table.private[local.parents_by_az[each.value.az]].id
}

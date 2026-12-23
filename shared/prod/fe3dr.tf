# Separate Fe3dr compute from Mark8ly and the RDS subnet group.
locals {
  fe3dr_subnets = {
    ap-south-1a = "10.10.21.0/26"
    ap-south-1b = "10.10.21.64/26"
  }
}

data "aws_route_table" "fe3dr_private" {
  for_each = local.fe3dr_subnets
  vpc_id   = data.aws_ssm_parameter.vpc_id.value
  tags     = { Name = "prod-private-${each.key}" }
  lifecycle {
    postcondition {
      condition     = alltrue([for route in self.routes : !startswith(coalesce(route.gateway_id, "none"), "igw-")])
      error_message = "Fe3dr workloads must never use an Internet Gateway route."
    }
  }
}

resource "aws_subnet" "fe3dr" {
  for_each                = local.fe3dr_subnets
  vpc_id                  = data.aws_ssm_parameter.vpc_id.value
  cidr_block              = each.value
  availability_zone       = each.key
  map_public_ip_on_launch = false
  tags                    = { Name = "prod-fe3dr-${each.key}", product = "fe3dr" }
}

resource "aws_route_table_association" "fe3dr" {
  for_each       = local.fe3dr_subnets
  subnet_id      = aws_subnet.fe3dr[each.key].id
  route_table_id = data.aws_route_table.fe3dr_private[each.key].id
}

resource "aws_ssm_parameter" "fe3dr_subnets" {
  name       = "/platform/network/clients/fe3dr/private-subnet-ids"
  type       = "String"
  value      = join(",", [for subnet in aws_subnet.fe3dr : subnet.id])
  depends_on = [aws_route_table_association.fe3dr]
}

resource "aws_vpc_security_group_egress_rule" "fe3dr_db" {
  security_group_id            = aws_security_group.client["fe3dr"].id
  referenced_security_group_id = aws_security_group.database.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_iam_role" "fe3dr" {
  name = "fe3dr-production-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::329930151578:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_8ab69c5dd7d925bd" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = { product = "fe3dr" }
}

resource "aws_iam_role_policy" "fe3dr" {
  name = "publish-fe3dr-production"
  role = aws_iam_role.fe3dr.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeImages", "ecr:DescribeRepositories", "ecr:DescribeImageScanFindings", "ecr:BatchGetImage"]
        Resource = [for repo in ["api", "auth-bff", "web"] : "arn:aws:ecr:ap-south-1:838547582458:repository/fe3dr-production/${repo}"]
      }
    ]
  })
}

mock_provider "aws" {
  mock_data "aws_route_table" { defaults = { routes = [] } }
}
mock_provider "aws" { alias = "us_east_1" }
run "fe3dr_access" {
  command = plan
  assert {
    condition     = toset([for s in aws_subnet.fe3dr : s.cidr_block]) == toset(["10.10.21.0/26", "10.10.21.64/26"]) && alltrue([for s in aws_subnet.fe3dr : !s.map_public_ip_on_launch]) && length(aws_route_table_association.fe3dr) == 2
    error_message = "Fe3dr needs dedicated private subnets."
  }
  assert {
    condition     = aws_vpc_security_group_egress_rule.fe3dr_db.to_port == 5432 && aws_iam_role.fe3dr.name == "fe3dr-production-deploy" && jsondecode(aws_iam_role.fe3dr.assume_role_policy).Statement[0].Principal.AWS == "arn:aws:iam::329930151578:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_Admin_8ab69c5dd7d925bd"
    error_message = "Limit access to the management role and Postgres."
  }
}

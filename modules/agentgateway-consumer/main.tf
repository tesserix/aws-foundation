terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.75.0" }
  }
}

variable "account_id" { type = string }
variable "vpc_id" { type = string }
variable "subnet_ids" { type = set(string) }
variable "caller_security_group_ids" { type = set(string) }
variable "gateway_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:bedrock-agentcore:ap-southeast-2:838547582458:gateway/[a-zA-Z0-9-]+$", var.gateway_arn))
    error_message = "Use the exact shared production Sydney gateway ARN."
  }
}
variable "environment" {
  type = string
  validation {
    condition     = contains(["development", "platform", "production"], var.environment)
    error_message = "Choose an explicit consumer environment."
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_security_group" "endpoint" {
  name_prefix = "agentgateway-endpoint-"
  description = "Named workload groups may reach only the managed gateway endpoint on TLS"
  vpc_id      = var.vpc_id
  tags = {
    managed-by       = "terraform", repository = "tesserix/aws-foundation", service = "agentgateway", owner = "platform"
    environment      = var.environment, cost-centre = "shared-ai", data-classification = "restricted", criticality = "tier-1"
    product          = "shared", Name = "agentgateway-production"
    consumer-account = var.account_id
  }
}

resource "aws_vpc_security_group_ingress_rule" "caller" {
  for_each                     = var.caller_security_group_ids
  security_group_id            = aws_security_group.endpoint.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  tags                         = aws_security_group.endpoint.tags
}

resource "aws_vpc_endpoint" "gateway" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.ap-southeast-2.bedrock-agentcore.gateway"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = "*", Action = "bedrock-agentcore:InvokeGateway", Resource = var.gateway_arn }]
  })
  tags = aws_security_group.endpoint.tags
  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.account_id && data.aws_region.current.region == "ap-southeast-2" && length(var.subnet_ids) >= 2 && length(var.caller_security_group_ids) > 0
      error_message = "PrivateLink requires verified consumer identity, two Sydney subnets and named caller groups. Existing Mumbai VPCs should use authenticated HTTPS rather than implicit cross-region peering."
    }
  }
}

output "endpoint_id" { value = aws_vpc_endpoint.gateway.id }

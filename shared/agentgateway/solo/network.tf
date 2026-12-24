data "aws_ssm_parameter" "vpc" {
  name            = "/platform/network/vpc-id"
  with_decryption = false
  lifecycle {
    postcondition {
      condition     = self.type == "String" && can(regex("^vpc-[0-9a-f]+$", self.value))
      error_message = "Expected the platform VPC identifier."
    }
  }
}
data "aws_ssm_parameter" "private" {
  name            = "/platform/network/private-subnet-ids"
  with_decryption = false
  lifecycle {
    postcondition {
      condition     = self.type == "StringList" && alltrue([for id in split(",", self.value) : can(regex("^subnet-[0-9a-f]+$", id))])
      error_message = "Expected platform private subnet IDs."
    }
  }
}
locals {
  vpc_id          = nonsensitive(data.aws_ssm_parameter.vpc.value)
  private_subnets = toset(split(",", nonsensitive(data.aws_ssm_parameter.private.value)))
}

resource "aws_security_group" "edge" {
  name   = "agentgateway-mumbai-edge"
  vpc_id = local.vpc_id
  ingress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = var.ingress_cidrs
  }
  # Staged probe access. Public runner ingress is added separately after WAF.
  dynamic "ingress" {
    for_each = var.registry == null ? [] : [1]
    content {
      protocol    = "tcp"
      from_port   = 8443
      to_port     = 8443
      cidr_blocks = var.ingress_cidrs
    }
  }
}
resource "aws_security_group" "tasks" {
  name   = "agentgateway-mumbai-tasks"
  vpc_id = local.vpc_id
  ingress {
    protocol        = "tcp"
    from_port       = 8080
    to_port         = 8080
    security_groups = [aws_security_group.edge.id]
  }
  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
}
resource "aws_vpc_security_group_egress_rule" "to_tasks" {
  security_group_id            = aws_security_group.edge.id
  referenced_security_group_id = aws_security_group.tasks.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}
resource "aws_lb" "solo" {
  name                       = "agentgateway-mumbai"
  subnets                    = var.public_subnets
  security_groups            = concat([aws_security_group.edge.id], aws_security_group.publisher[*].id, aws_security_group.https[*].id)
  drop_invalid_header_fields = true
  enable_deletion_protection = true
  idle_timeout               = 120
  lifecycle {
    precondition {
      condition     = length(var.public_subnets) >= 2 && length(local.private_subnets) >= 2 && length(setintersection(local.private_subnets, var.public_subnets)) == 0
      error_message = "Provide separate public and private subnets in two Mumbai availability zones."
    }
  }
}
resource "aws_lb_target_group" "solo" {
  name        = "agentgateway-mumbai"
  vpc_id      = local.vpc_id
  target_type = "ip"
  port        = 8080
  protocol    = "HTTP"
  health_check {
    path              = "/ready"
    interval          = 15
    healthy_threshold = 2
  }
}
resource "aws_lb_listener" "tls" {
  load_balancer_arn = aws_lb.solo.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      status_code  = "404"
    }
  }
}
resource "aws_lb_listener_rule" "chat" {
  listener_arn = aws_lb_listener.tls.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.solo.arn
  }
  condition {
    host_header { values = ["agentgateway.tesserix.app"] }
  }
  condition {
    path_pattern { values = ["/v1/chat/completions", "/v1/speech"] }
  }
  condition {
    http_request_method { values = ["POST", "OPTIONS"] }
  }
}
output "probe_origin" { value = aws_lb.solo.dns_name }

resource "aws_wafv2_web_acl" "edge" {
  name  = local.name
  scope = "REGIONAL"
  default_action {
    allow {}
  }
  rule {
    name     = "ChatBurst"
    priority = 0
    action {
      block {
        custom_response { response_code = 429 }
      }
    }
    statement {
      rate_based_statement {
        aggregate_key_type    = "IP"
        evaluation_window_sec = 60
        limit                 = 120
        scope_down_statement {
          regex_match_statement {
            regex_string = "^/(v1/chat/completions|v1/speech|v1/roamie/live|console/chat)$"
            field_to_match {
              uri_path {}
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AgentGatewayChatBurst"
      sampled_requests_enabled   = false
    }
  }
  rule {
    name     = "SourceBurst"
    priority = 1
    action {
      block {
        custom_response { response_code = 429 }
      }
    }
    statement {
      rate_based_statement {
        aggregate_key_type    = "IP"
        evaluation_window_sec = 60
        limit                 = 300
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AgentGatewaySourceBurst"
      sampled_requests_enabled   = false
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "AgentGatewayMumbai"
    sampled_requests_enabled   = false
  }
}
resource "aws_wafv2_web_acl_association" "edge" {
  resource_arn = aws_lb.solo.arn
  web_acl_arn  = aws_wafv2_web_acl.edge.arn
}

resource "aws_lb_listener_rule" "readiness" {
  listener_arn = aws_lb_listener.tls.arn
  priority     = 11
  action {
    type  = "authenticate-cognito"
    order = 1
    authenticate_cognito {
      user_pool_arn                       = "arn:aws:cognito-idp:ap-south-1:916521377677:userpool/ap-south-1_aOLumCLlG"
      user_pool_client_id                 = var.browser_client_id
      user_pool_domain                    = "tesserix-platform-agents"
      authentication_request_extra_params = { identity_provider = "Google" }
      session_cookie_name                 = "GatewaySession"
      session_timeout                     = 3600
      scope                               = "openid email profile"
      on_unauthenticated_request          = "authenticate"
    }
  }
  action {
    order            = 2
    type             = "forward"
    target_group_arn = aws_lb_target_group.solo.arn
  }
  condition {
    host_header { values = ["agentgateway.tesserix.app"] }
  }
  condition {
    path_pattern { regex_values = ["^/(console/.*|oauth2/idpresponse|platform|raw-config|cel|settings|settings/.*|llm/.*|mcp/.*|traffic/.*)?$"] }
  }
  # Cognito authenticates all console methods. The adapter permits only exact API routes.
}

# Cognito token and userinfo endpoints use public TLS addresses.
resource "aws_vpc_security_group_egress_rule" "cognito" {
  security_group_id = aws_security_group.edge.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

variable "public_https" {
  type        = bool
  default     = false
  description = "Enable only after successful authenticated origin checks."
}

resource "aws_security_group" "https" {
  count  = var.public_https ? 1 : 0
  name   = "platform-agents-authenticated-https"
  vpc_id = local.vpc_id
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

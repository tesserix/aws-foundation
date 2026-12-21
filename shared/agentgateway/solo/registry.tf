# Enable only after recovering the catalog and validating tenant keys.
variable "registry" {
  default = null
  type = object({
    enable_github_ingress = optional(bool, false)
    image                 = string
    browser_image         = string
    secret_arn            = string
    certificate_arn       = string
    postgres_client_sg    = string
  })
  validation {
    condition = var.registry == null ? true : (
      can(regex("^916521377677[.]dkr[.]ecr[.]ap-south-1[.]amazonaws[.]com/agentic-registry@sha256:[a-f0-9]{64}$", var.registry.image)) &&
      can(regex("^916521377677[.]dkr[.]ecr[.]ap-south-1[.]amazonaws[.]com/agentic-registry@sha256:[a-f0-9]{64}$", var.registry.browser_image)) &&
      can(regex("^arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentic-registry-[a-zA-Z0-9]{6}$", var.registry.secret_arn)) &&
      can(regex("^arn:aws:acm:ap-south-1:916521377677:certificate/[a-f0-9-]{36}$", var.registry.certificate_arn)) &&
      can(regex("^sg-[a-f0-9]{17}$", var.registry.postgres_client_sg))
    )
    error_message = "Use a pinned Mumbai platform image, dedicated secret, issued certificate and database client group."
  }
}
locals {
  gateway_catalog_path = "^/v0/(skills|agents|tools|mcpservers|prompts|blueprints|workflows)(/[^/]+)?$"
  catalog_paths = [
    "^/((assets|v0)/.*|oauth2/idpresponse|settings/api-credentials|onboarding|healthz)?$",
    "^/(skills|agents|tools|mcpservers|prompts|blueprints|workflows)(/[^/]+)?/?$"
  ]
  registry_environment = {
    AUTO_MIGRATE        = "false"
    STORE_BACKEND       = "postgres"
    ADDR                = "127.0.0.1:8081"
    AUTH_MODE           = "trusted-header"
    AUTH_ISSUER         = "https://cognito-idp.ap-south-1.amazonaws.com/ap-south-1_aOLumCLlG"
    AUTH_JWKS_URL       = "https://cognito-idp.ap-south-1.amazonaws.com/ap-south-1_aOLumCLlG/.well-known/jwks.json"
    AUTH_AUDIENCE       = var.browser_client_id
    AUTH_GROUPS_CLAIM   = "cognito:groups"
    AUTH_TENANT_CLAIM   = "custom:tenant"
    AUTH_ANONYMOUS_ROLE = "read"
    AUTH_TRUSTED_PROXY  = "true"
    SIGNING_DEV         = "false"
    SEED_EXAMPLES       = "false"
    PUBLIC_BASE_URL     = "https://aregistry.tesserix.app"
  }
  registry_count   = var.registry == null ? 0 : 1
  publisher_events = ["push", "workflow_dispatch"]
  publisher_claims = {
    aud                 = ["agentregistry-publisher.tesserix.app"]
    repository          = ["tesserix/ai-agents"]
    repository_id       = ["1338370233"]
    repository_owner_id = ["263674381"]
    ref                 = ["refs/heads/main"]
    workflow_ref        = ["tesserix/ai-agents/.github/workflows/publish.yml@refs/heads/main"]
  }
}
resource "aws_lb_listener_certificate" "registry" {
  count           = local.registry_count
  listener_arn    = aws_lb_listener.tls.arn
  certificate_arn = var.registry.certificate_arn
}
resource "aws_lb_target_group" "registry" {
  count       = local.registry_count
  name        = "agentic-registry"
  target_type = "ip"
  protocol    = "HTTP"
  port        = 8080
  vpc_id      = local.vpc_id
  health_check { path = "/healthz" }
}
resource "aws_lb_listener_rule" "publish" {
  count        = local.registry_count * length(local.publisher_events)
  listener_arn = aws_lb_listener.publisher[0].arn
  priority     = 20 + count.index
  action {
    type  = "jwt-validation"
    order = 1
    jwt_validation {
      issuer        = "https://token.actions.githubusercontent.com"
      jwks_endpoint = "https://token.actions.githubusercontent.com/.well-known/jwks"
      dynamic "additional_claim" {
        for_each = merge(local.publisher_claims, { event_name = [local.publisher_events[count.index]] })
        content {
          name   = additional_claim.key
          format = "single-string"
          values = additional_claim.value
        }
      }
    }
  }
  action {
    type             = "forward"
    order            = 2
    target_group_arn = aws_lb_target_group.registry[0].arn
  }
  condition {
    host_header { values = ["publish-aregistry.tesserix.app"] }
  }
  condition {
    path_pattern { values = ["/v0/apply"] }
  }
  condition {
    http_request_method { values = ["POST"] }
  }
  # Select the rule before ALB validates the same event in the signed JWT.
  condition {
    http_header {
      http_header_name = "X-Publisher-Event"
      values           = [local.publisher_events[count.index]]
    }
  }
}
resource "aws_lb_listener_rule" "catalog" {
  count        = local.registry_count * 2
  listener_arn = aws_lb_listener.tls.arn
  priority     = 21 + count.index
  action {
    type  = "authenticate-cognito"
    order = 1
    authenticate_cognito {
      user_pool_arn                       = "arn:aws:cognito-idp:ap-south-1:916521377677:userpool/ap-south-1_aOLumCLlG"
      user_pool_client_id                 = var.browser_client_id
      user_pool_domain                    = "tesserix-platform-agents"
      authentication_request_extra_params = { identity_provider = "Google" }
      session_cookie_name                 = "RegistrySession"
      session_timeout                     = 3600
      scope                               = "openid email profile"
      on_unauthenticated_request          = "authenticate"
    }
  }
  action {
    order            = 2
    type             = "forward"
    target_group_arn = aws_lb_target_group.registry[0].arn
  }
  condition {
    host_header { values = ["aregistry.tesserix.app"] }
  }
  condition {
    # A browser refresh requests the SPA route directly from the listener.
    path_pattern {
      values       = count.index == 1 ? ["/v0/*"] : null
      regex_values = count.index == 0 ? local.catalog_paths : null
    }
  }
  condition {
    http_request_method { values = count.index == 0 ? ["GET"] : ["POST", "PUT", "DELETE"] }
  }
}
resource "aws_iam_role" "registry" {
  count              = local.registry_count
  name               = "agentic-registry-execution"
  assume_role_policy = local.trust
}
resource "aws_cloudwatch_log_group" "registry" {
  count             = local.registry_count
  name              = "/ecs/agentic-registry"
  retention_in_days = 14
}
resource "aws_iam_role_policy" "registry" {
  count = local.registry_count
  role  = aws_iam_role.registry[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"], Resource = "arn:aws:ecr:ap-south-1:916521377677:repository/agentic-registry" },
      { Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = var.registry.secret_arn },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.registry[0].arn}:*" }
    ]
  })
}
resource "aws_ecs_task_definition" "registry" {
  count                    = local.registry_count
  family                   = "agentic-registry"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.registry[0].arn
  container_definitions = jsonencode([{
    name                   = "registry"
    image                  = var.registry.image
    essential              = true
    readonlyRootFilesystem = true
    user                   = "1000:1000"
    environment            = [for k, v in local.registry_environment : { name = k, value = v }]
    secrets                = [for k in ["DATABASE_URL", "AUTH_DEPLOY_KEYS", "SIGNING_PRIVATE_KEY"] : { name = k, valueFrom = "${var.registry.secret_arn}:${k}::" }]
    logConfiguration       = { logDriver = "awslogs", options = { awslogs-group = aws_cloudwatch_log_group.registry[0].name, awslogs-region = "ap-south-1", awslogs-stream-prefix = "registry" } }
    }, {
    name                   = "browser"
    image                  = var.registry.browser_image
    essential              = true
    readonlyRootFilesystem = true
    user                   = "1000:1000"
    portMappings           = [{ containerPort = 8080 }]
    environment            = [{ name = "BROWSER_APP", value = var.browser_client_id }]
    logConfiguration       = { logDriver = "awslogs", options = { awslogs-group = aws_cloudwatch_log_group.registry[0].name, awslogs-region = "ap-south-1", awslogs-stream-prefix = "browser" } }
  }])
}
resource "aws_ecs_service" "registry" {
  count           = local.registry_count
  name            = "agentic-registry"
  cluster         = aws_ecs_cluster.solo.id
  launch_type     = "FARGATE"
  task_definition = aws_ecs_task_definition.registry[0].arn
  desired_count   = 2

  lifecycle {
    ignore_changes = [desired_count]
  }

  deployment_maximum_percent        = 150
  wait_for_steady_state             = true
  health_check_grace_period_seconds = 60
  network_configuration {
    security_groups  = [aws_security_group.tasks.id, var.registry.postgres_client_sg]
    subnets          = [for k, subnet in aws_subnet.workload : subnet.id if startswith(k, "registry_")]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.registry[0].arn
    container_name   = "browser"
    container_port   = 8080
  }
  depends_on = [aws_route_table_association.workload, aws_lb_listener_certificate.registry, aws_lb_listener_rule.publish, aws_lb_listener_rule.catalog, aws_iam_role_policy.registry, aws_wafv2_web_acl_association.edge]
}

resource "aws_lb_listener" "publisher" {
  count             = local.registry_count
  load_balancer_arn = aws_lb.solo.arn
  port              = 8443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.registry.certificate_arn
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      status_code  = "403"
    }
  }
}

# Keep consumer traffic and dynamic GitHub-hosted runners on different listeners.
resource "aws_security_group" "publisher" {
  count  = try(var.registry.enable_github_ingress, false) ? 1 : 0
  name   = "agentic-registry-publisher"
  vpc_id = local.vpc_id
  ingress {
    protocol    = "tcp"
    from_port   = 8443
    to_port     = 8443
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# One catalog behind both names. No copies, write access or publishing grants.
resource "aws_lb_listener_rule" "gateway_catalog" {
  count        = local.registry_count
  listener_arn = aws_lb_listener.tls.arn
  priority     = 12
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
    target_group_arn = aws_lb_target_group.registry[0].arn
  }
  condition {
    host_header { values = ["agentgateway.tesserix.app"] }
  }
  condition {
    http_request_method { values = ["GET"] }
  }
  condition {
    path_pattern { regex_values = [local.gateway_catalog_path] }
  }
  transform {
    type = "host-header-rewrite"
    host_header_rewrite_config {
      rewrite {
        regex   = "^agentgateway[.]tesserix[.]app(:443)?$"
        replace = "aregistry.tesserix.app"
      }
    }
  }
}

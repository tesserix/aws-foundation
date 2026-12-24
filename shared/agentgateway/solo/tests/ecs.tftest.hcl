mock_provider "aws" {
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::916521377677:role/agentgateway-platform-vertex" }
  }
}
override_data {
  target = data.aws_ssm_parameter.vpc
  values = { type = "String", value = "vpc-11111111111111111" }
}
override_data {
  target = data.aws_ssm_parameter.private
  values = { type = "StringList", value = "subnet-11111111111111111,subnet-22222222222222222" }
}
override_data {
  target = data.aws_subnet.parent["subnet-11111111111111111"]
  values = { availability_zone = "ap-south-1a", vpc_id = "vpc-11111111111111111" }
}
override_data {
  target = data.aws_subnet.parent["subnet-22222222222222222"]
  values = { availability_zone = "ap-south-1b", vpc_id = "vpc-11111111111111111" }
}
variables {
  browser_client_id = "xyz12345123456789012345678"
  clients           = { platform = "abc12345123456789012345678", development = "abc12345123456789012345679" }
  vertex_model      = "google/gemini-3.5-flash-lite"
  bedrock_model     = "openai.gpt-oss-20b-1:0"
  adapter_image     = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  public_subnets    = ["subnet-33333333333333333", "subnet-44444444444444444"]
  certificate_arn   = "arn:aws:acm:ap-south-1:916521377677:certificate/11111111-1111-1111-1111-111111111111"
  ingress_cidrs     = ["192.0.2.1/32"]
}
run "private_mumbai_service" {
  command = plan
  assert {
    condition     = aws_ecs_service.solo.desired_count == 2 && !aws_ecs_service.solo.network_configuration[0].assign_public_ip && aws_lb_target_group.solo.port == 8080
    error_message = "Only the bounded front door on private tasks can be exposed."
  }
}
run "reject_cross_region_models" {
  command = plan
  variables { bedrock_model = "apac.amazon.nova-micro-v1:0" }
  expect_failures = [var.bedrock_model]
}
run "reject_cel_injection" {
  command = plan
  variables { clients = { platform = "x' || true" } }
  expect_failures = [var.clients]
}
run "deny_public_probe" {
  command = plan
  variables { ingress_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.ingress_cidrs]
}

run "regional_abuse_protection" {
  command = plan
  assert {
    condition     = aws_wafv2_web_acl.edge.scope == "REGIONAL" && length(aws_wafv2_web_acl.edge.rule) == 2
    error_message = "The HTTPS entrypoint needs a regional per-IP ceiling."
  }
}

run "deny_product_image" {
  command = plan
  variables { adapter_image = "838547582458.dkr.ecr.ap-south-1.amazonaws.com/agentgateway-adapter@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  expect_failures = [var.adapter_image]
}
run "reject_shared_identity" {
  command = plan
  variables { clients = { development = "abc12345123456789012345678", production = "abc12345123456789012345678" } }
  expect_failures = [var.clients]
}
run "platform_network_contract" {
  command = plan
  assert {
    condition = (
      data.aws_ssm_parameter.vpc.name == "/platform/network/vpc-id" &&
      data.aws_ssm_parameter.private.name == "/platform/network/private-subnet-ids" &&
      aws_security_group.tasks.vpc_id == "vpc-11111111111111111" &&
      length(aws_subnet.workload) == 2 &&
      alltrue([for subnet in aws_subnet.workload : !subnet.map_public_ip_on_launch])
    )
    error_message = "Resolve the platform VPC and private subnets from foundation only."
  }
}
run "private_subnets_cannot_become_public_ingress" {
  command = plan
  variables { public_subnets = ["subnet-11111111111111111", "subnet-44444444444444444"] }
  expect_failures = [aws_lb.solo]
}

run "registry_off_without_recovered_state" {
  command = plan
  assert {
    condition     = length(aws_ecs_service.registry) == 0 && length(aws_lb_listener_rule.publish) == 0
    error_message = "Do not start an empty registry by default."
  }
}
run "registry_isolated_publisher" {
  command = plan
  variables {
    registry = {
      browser_image      = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentic-registry@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
      image              = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentic-registry@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      secret_arn         = "arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentic-registry-AbCd12"
      certificate_arn    = "arn:aws:acm:ap-south-1:916521377677:certificate/22222222-2222-2222-2222-222222222222"
      postgres_client_sg = "sg-1234567890abcdef0"
    }
  }
  assert {
    condition = (
      aws_lb_listener_rule.gateway_catalog[0].action[0].type == "authenticate-cognito" &&
      one(aws_lb_listener_rule.gateway_catalog[0].action[0].authenticate_cognito).session_cookie_name == "GatewaySession" &&
      one(one(one(aws_lb_listener_rule.gateway_catalog[0].transform).host_header_rewrite_config).rewrite).replace == "aregistry.tesserix.app" &&
      anytrue([for c in aws_lb_listener_rule.gateway_catalog[0].condition : try(one(c.http_request_method).values == toset(["GET"]), false)]) &&
      alltrue([for path in ["/v0/skills", "/v0/agents", "/v0/tools", "/v0/mcpservers"] : can(regex(local.gateway_catalog_path, path))]) &&
      alltrue([for path in ["/v0/apply", "/v0/settings/api-credentials", "/v0/agentgateway/import", "/v1/chat/completions"] : !can(regex(local.gateway_catalog_path, path))])
    )
    error_message = "Share only authenticated catalog reads through the gateway."
  }
  assert {
    condition = (
      alltrue([for path in ["/healthz", "/skills", "/skills/demo", "/agents", "/tools/", "/mcpservers", "/prompts", "/blueprints", "/workflows", "/settings/api-credentials", "/onboarding", "/v0/skills", "/assets/main.js", "/oauth2/idpresponse", "/"] :
        anytrue([for pattern in local.catalog_paths : can(regex(pattern, path))])
      ]) &&
      alltrue([for pattern in local.catalog_paths :
        length(pattern) <= 128 && !can(regex(pattern, "/admin")) && !can(regex(pattern, "/skills/a/b"))
      ]) &&
      anytrue([for c in aws_lb_listener_rule.catalog[0].condition : try(one(c.path_pattern).regex_values == toset(local.catalog_paths), false)]) &&
      anytrue([for c in aws_lb_listener_rule.catalog[0].condition : try(tolist(one(c.http_request_method).values) == tolist(["GET"]), false)])
    )
    error_message = "Allow authenticated registry deep links and refreshes only on supported GET routes."
  }
  assert {
    condition = (
      length(aws_security_group.publisher) == 0 &&
      aws_lb_listener_rule.catalog[0].action[0].type == "authenticate-cognito" &&
      aws_lb_listener_rule.readiness.action[0].type == "authenticate-cognito" &&
      local.registry_environment.AUTH_MODE == "trusted-header" &&
      local.registry_environment.ADDR == "127.0.0.1:8081" &&
      length(jsondecode(aws_ecs_task_definition.registry[0].container_definitions)) == 2 &&
      !can(jsondecode(aws_ecs_task_definition.registry[0].container_definitions)[1].secrets) &&
      aws_lb_listener_rule.catalog[1].action[0].type == "authenticate-cognito" &&
      anytrue([for c in aws_lb_listener_rule.catalog[1].condition : try(contains(one(c.path_pattern).values, "/v0/*"), false)]) &&
      local.registry_environment.AUTO_MIGRATE == "false" &&
      length(aws_subnet.workload) == 4 &&
      length(aws_route_table_association.workload) == 4 &&
      length(distinct([for subnet in aws_subnet.workload : subnet.cidr_block])) == 4 &&
      local.registry_environment.AUTH_TRUSTED_PROXY == "true" &&
      aws_lb_listener.publisher[0].port == 8443 &&
      aws_lb_listener.publisher[0].default_action[0].type == "fixed-response" &&
      !aws_ecs_service.registry[0].network_configuration[0].assign_public_ip &&
      length(aws_lb_listener_rule.publish) == 2 &&
      alltrue([for i, rule in aws_lb_listener_rule.publish :
        anytrue([for c in rule.condition : try(one(c.http_header).http_header_name == "X-Publisher-Event" && contains(one(c.http_header).values, ["push", "workflow_dispatch"][i]), false)]) &&
        length(rule.action[0].jwt_validation[0].additional_claim) == 7 &&
        alltrue([for claim in rule.action[0].jwt_validation[0].additional_claim :
          length(claim.values) == 1 && (claim.name != "event_name" || contains(claim.values, ["push", "workflow_dispatch"][i]))
        ])
      ]) &&
      aws_lb_listener_rule.publish[0].action[0].type == "jwt-validation" &&
      length(aws_lb_listener_rule.publish[0].action[0].jwt_validation[0].additional_claim) == 7 &&
      aws_lb_listener_rule.publish[0].action[1].type == "forward" &&
      aws_ecs_task_definition.registry[0].task_role_arn == null
    )
    error_message = "Only a verified GitHub workflow may reach writes. No model permissions for registry."
  }
}

run "publisher_only_on_separate_port" {
  command = plan
  variables {
    registry = {
      enable_github_ingress = true

      browser_image      = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentic-registry@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
      image              = "916521377677.dkr.ecr.ap-south-1.amazonaws.com/agentic-registry@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      secret_arn         = "arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentic-registry-AbCd12"
      certificate_arn    = "arn:aws:acm:ap-south-1:916521377677:certificate/22222222-2222-2222-2222-222222222222"
      postgres_client_sg = "sg-1234567890abcdef0"
    }
  }
  assert {
    condition     = one(aws_security_group.publisher[0].ingress).from_port == 8443 && one(aws_security_group.publisher[0].ingress).to_port == 8443 && alltrue([for rule in aws_security_group.edge.ingress : !contains(rule.cidr_blocks, "0.0.0.0/0")])
    error_message = "The GitHub runner exception must never expose the chat or catalog listener."
  }
}

run "browser_callback_and_cognito_egress" {
  command = plan
  assert {
    condition = (
      anytrue([for c in aws_lb_listener_rule.readiness.condition : try(contains(one(c.path_pattern).regex_values, "^/(console/.*|oauth2/idpresponse|platform|raw-config|cel|settings|settings/.*|llm/.*|mcp/.*|traffic/.*)?$"), false)]) &&
      aws_lb_listener_rule.readiness.action[0].type == "authenticate-cognito" &&
      aws_vpc_security_group_egress_rule.cognito.from_port == 443 &&
      aws_vpc_security_group_egress_rule.cognito.to_port == 443
    )
    error_message = "Allow the ALB to process Google's Cognito callback and reach the token endpoint."
  }
}

run "cutover_is_opt_in" {
  command = plan
  assert {
    condition     = length(aws_security_group.https) == 0
    error_message = "New installations must start with probes only."
  }
}
run "cutover_opens_only_authenticated_tls" {
  command = plan
  variables { public_https = true }
  assert {
    condition = (
      one(aws_security_group.https[0].ingress).from_port == 443 &&
      one(aws_security_group.https[0].ingress).to_port == 443 &&
      aws_lb_listener_rule.readiness.action[0].type == "authenticate-cognito" &&
      aws_lb_listener.tls.default_action[0].type == "fixed-response" &&
      aws_ecs_service.solo.deployment_minimum_healthy_percent == 100
    )
    error_message = "Do not expose publisher, admin or task ports during HTTPS cutover."
  }
}

run "short_cognito_identifier" {
  command = plan
  variables { clients = { weather = "abc1234512345678901234567" } }
}

run "native_admin_uses_shared_postgres_and_keeps_admin_private" {
  command = plan
  variables {
    console_database = {
      secret_arn = "arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentgateway-db-abcdef"
      client_sg  = "sg-0123456789abcdef0"
    }
  }
  assert {
    condition = (
      jsondecode(local.config).llm.models == jsondecode(local.baseline).llm.models &&
      contains(aws_ecs_service.solo.network_configuration[0].security_groups, var.console_database.client_sg) &&
      jsondecode(jsondecode(aws_ecs_task_definition.solo.container_definitions)[0].command[1]).config.storage.mode == "hybrid" &&
      jsondecode(aws_ecs_task_definition.solo.container_definitions)[0].secrets[0].name == "GATEWAY_DATABASE_URL" &&
      !strcontains(aws_ecs_task_definition.solo.container_definitions, "postgres://") &&
      !strcontains(aws_ecs_task_definition.solo.container_definitions, "15000")
    )
    error_message = "Use task-local admin and inject the isolated DB secret only in Solo."
  }
}

run "seeded_console_owns_models_but_keeps_platform_policy" {
  command = plan
  variables {
    console_database = {
      secret_arn    = "arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentgateway-db-abcdef"
      client_sg     = "sg-0123456789abcdef0"
      models_seeded = true
    }
  }
  assert {
    condition = (
      jsondecode(local.config).config.logging.database.enabled &&
      jsondecode(local.config).frontendPolicies.accessLog.database.llm == "metadata" &&
      anytrue([for c in aws_lb_listener_rule.chat.condition : try(one(c.http_request_method).values == toset(["OPTIONS", "POST"]), false)]) &&
      !can(jsondecode(local.config).llm.models) &&
      jsondecode(local.config).llm.policies == jsondecode(local.baseline).llm.policies &&
      jsondecode(local.config).llm.port == jsondecode(local.baseline).llm.port
    )
    error_message = "After seeding, only the model definitions move to the database."
  }
}

run "only_regional_bedrock_models_can_be_invoked" {
  command = plan
  assert {
    condition = toset(jsondecode(aws_iam_role_policy.invoke.policy).Statement[0].Resource) == toset([
      for id in ["openai.gpt-oss-20b-1:0", "openai.gpt-oss-120b-1:0", "google.gemma-3-4b-it", "mistral.ministral-3-3b-instruct", "qwen.qwen3-32b-v1:0", "moonshotai.kimi-k2.5", "mistral.ministral-3-14b-instruct", "qwen.qwen3-235b-a22b-2507-v1:0"] :
      "arn:aws:bedrock:ap-south-1::foundation-model/${id}"
    ])
    error_message = "Grant only direct Mumbai invocations of the reviewed Bedrock models."
  }
}

run "bounded_audit_alerts" {
  command = plan
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.gateway) == 3 && alltrue([for alarm in aws_cloudwatch_metric_alarm.gateway : alarm.treat_missing_data == "notBreaching" && alarm.period == 300])
    error_message = "Authentication, throttling and server failures need alarms that tolerate scheduled shutdown."
  }
}

run "bounded_gateway_scaling" {
  command = plan
  assert {
    condition     = aws_appautoscaling_target.gateway.min_capacity == 1 && aws_appautoscaling_target.gateway.max_capacity == 6 && aws_ecs_service.solo.deployment_maximum_percent >= 200 && aws_ecs_service.solo.deployment_minimum_healthy_percent == 100
    error_message = "Allow a replacement even at the idle floor, and cap steady cost."
  }
  assert {
    condition     = length(aws_appautoscaling_policy.gateway) == 3 && alltrue([for p in aws_appautoscaling_policy.gateway : p.target_tracking_scaling_policy_configuration[0].scale_in_cooldown >= 300 && p.target_tracking_scaling_policy_configuration[0].scale_out_cooldown <= 60])
    error_message = "Respond quickly to demand and avoid downscaling during brief pauses."
  }
}

run "gateway_only_live_audio" {
  command = plan
  assert {
    condition     = anytrue([for c in aws_lb_listener_rule.live.condition : try(one(c.path_pattern).values == toset(["/v1/roamie/live"]), false)]) && anytrue([for c in aws_lb_listener_rule.live.condition : try(one(c.http_request_method).values == toset(["GET"]), false)]) && jsondecode(aws_iam_role_policy.transcription.policy).Statement[0].Condition.StringEquals["aws:RequestedRegion"] == "ap-south-1"
    error_message = "Restrict live WebSockets to the Roamie path and Mumbai recognition."
  }
}
run "live_capacity" {
  command = plan
  assert {
    condition     = aws_appautoscaling_policy.live.target_tracking_scaling_policy_configuration[0].target_value == 10 && aws_cloudwatch_dashboard.roamie.dashboard_name == "Roamie-Mumbai"
    error_message = "Scale before WebSocket slots fill and expose model usage."
  }
}

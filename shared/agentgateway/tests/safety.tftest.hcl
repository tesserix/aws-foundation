mock_provider "aws" {
  override_during = plan
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::838547582458:role/agentgateway-production-runtime" }
  }
  mock_resource "aws_bedrockagentcore_policy_engine" {
    defaults = { policy_engine_arn = "arn:aws:bedrock-agentcore:ap-southeast-2:838547582458:policy-engine/agentgateway_production-synthetic" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:ap-southeast-2:838547582458:function:agentgateway-production-control" }
  }
  mock_resource "aws_lambda_function_url" {
    defaults = { function_url = "https://synthetic.lambda-url.ap-southeast-2.on.aws/" }
  }
  mock_resource "aws_bedrockagentcore_gateway" {
    defaults = {
      gateway_arn = "arn:aws:bedrock-agentcore:ap-southeast-2:838547582458:gateway/agentgateway-production-synthetic"
      gateway_id  = "agentgateway-production-synthetic"
      gateway_url = "https://agentgateway-production-synthetic.gateway.bedrock-agentcore.ap-southeast-2.amazonaws.com"
    }
  }
}
mock_provider "aws" { alias = "edge" }
mock_provider "aws" {
  alias = "foundation"
  mock_data "aws_ssm_parameter" {
    defaults = { type = "String", value = "arn:aws:wafv2:us-east-1:838547582458:global/webacl/prod-cloudfront/139d394f-9597-49ac-b685-ed28817eb37e" }
  }
}
mock_provider "archive" {}

variables {
  require_vertex = false
  clients = {
    synthetic = { client_id = "synthetic-production", account_id = "838547582458", environment = "production", requests_per_min = 30, tokens_per_min = 10000 }
  }
  bedrock_models = { "approved-model" = ["arn:aws:bedrock:ap-southeast-2::foundation-model/approved-model"] }
}

run "gateway_requires_authenticated_clients_and_enforced_policy" {
  command = plan
  assert {
    condition     = aws_bedrockagentcore_gateway.production.authorizer_type == "CUSTOM_JWT" && aws_bedrockagentcore_gateway.production.policy_engine_configuration[0].mode == "ENFORCE" && aws_bedrockagentcore_gateway.production.authorizer_configuration[0].custom_jwt_authorizer[0].allowed_clients == toset(["synthetic-production"])
    error_message = "The shared gateway must never accept arbitrary JWT clients or disable policy enforcement."
  }
  assert {
    condition     = aws_cloudfront_distribution.gateway.web_acl_id == "arn:aws:wafv2:us-east-1:838547582458:global/webacl/prod-cloudfront/139d394f-9597-49ac-b685-ed28817eb37e"
    error_message = "Reuse foundation's published production WAF contract by default."
  }
  assert {
    condition     = length(aws_lambda_function.vertex) == 0 && length(aws_bedrockagentcore_gateway_target.vertex) == 0
    error_message = "No incomplete Vertex identity may silently produce a target."
  }
  assert {
    condition     = length(aws_cloudformation_stack.guardrails) == 5 && alltrue([for s in aws_cloudformation_stack.guardrails : strcontains(s.template_body, "Policy")])
    error_message = "Input/output content, injection and PII guardrail policies must be provisioned."
  }
  assert {
    condition     = length(aws_cloudfront_distribution.gateway.aliases) == 0 && aws_cloudfront_distribution.gateway.default_cache_behavior[0].cache_policy_id == "413f1609-f3f8-4c54-bc79-0589f8b5c738"
    error_message = "A plan must not take over the live domain or cache authenticated model responses."
  }
}

run "vertex_function_url_is_iam_only_and_gcp_is_keyless" {
  command = plan
  variables {
    vertex = {
      project_id      = "synthetic-project"
      wif_audience    = "//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/agentgateway-production/providers/aws-production"
      service_account = "agentgateway@synthetic-project.iam.gserviceaccount.com"
      models          = ["google/gemini-2.5-flash"]
    }
  }
  assert {
    condition     = aws_lambda_function_url.vertex[0].authorization_type == "AWS_IAM" && aws_lambda_function_url.vertex[0].invoke_mode == "RESPONSE_STREAM" && aws_lambda_function.vertex[0].environment[0].variables.VERTEX_LOCATION == "australia-southeast1"
    error_message = "Vertex must use a private-authority streaming origin and an explicit AU location."
  }
  assert {
    condition     = aws_lambda_function.vertex[0].environment[0].variables.GCP_WIF_AUDIENCE == var.vertex.wif_audience && !contains(keys(aws_lambda_function.vertex[0].environment[0].variables), "GOOGLE_APPLICATION_CREDENTIALS")
    error_message = "Never add a static GCP service-account key."
  }
}

run "reject_duplicate_environment_clients" {
  command = plan
  variables {
    clients = {
      a = { client_id = "shared", account_id = "838547582458", environment = "production", requests_per_min = 30, tokens_per_min = 10000 }
      b = { client_id = "shared", account_id = "737498657979", environment = "development", requests_per_min = 10, tokens_per_min = 1000 }
    }
  }
  expect_failures = [var.clients]
}

run "reject_cross_region_models" {
  command = plan
  variables { bedrock_models = { "unapproved" = ["arn:aws:bedrock:us-east-1::foundation-model/unapproved"] } }
  expect_failures = [var.bedrock_models]
}

run "domain_requires_certificate_and_waf" {
  command = plan
  variables { enable_domain = true }
  expect_failures = [aws_cloudfront_distribution.gateway]
}

run "production_cannot_silently_omit_vertex" {
  command = plan
  variables { require_vertex = true }
  expect_failures = [aws_bedrockagentcore_gateway.production]
}

run "fallback_only_uses_availability_triggers" {
  command = plan
  variables {
    vertex = {
      project_id      = "synthetic-project"
      wif_audience    = "//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/agentgateway-production/providers/aws-production"
      service_account = "agentgateway@synthetic-project.iam.gserviceaccount.com"
      models          = ["google/gemini-2.5-flash"]
    }
    model_aliases         = { chat-fast = { vertex_model = "google/gemini-2.5-flash", bedrock_model = "approved-model", priority = 100 } }
    enable_model_fallback = true
  }
  assert {
    condition     = jsondecode(aws_cloudformation_stack.routing["chat-fast"].template_body).Resources.Route.Properties.Actions[0].routeToTarget.staticRoute.fallback.triggerOn.statusCodes == ["429", "503", "504"]
    error_message = "Auth errors, invalid requests and safety denials must not trigger provider fallback."
  }
}

run "limits_follow_client_identity_and_unknown_clients_get_zero" {
  command = plan
  assert {
    condition = (
      local.rate_entries[0].dimensions["$.context.jwt.client_id"] == "synthetic-production" &&
      local.rate_entries[0].requests[0].rate == 30 && local.rate_entries[0].tokens[0].rate == 10000 &&
      local.rate_entries[0].requests[0].period == "minute" && local.rate_entries[0].tokens[0].period == "minute" &&
      local.rate_entries[1].dimensions["$.context.jwt.client_id"] == "*" &&
      local.rate_entries[1].requests[0].rate == 0 && local.rate_entries[1].tokens[0].rate == 0
    )
    error_message = "Apply both minute limits to the exact client and give unknown clients no quota."
  }
}

run "deny_mixed_environments" {
  command = plan
  variables {
    clients = {
      invalid = { client_id = "synthetic", account_id = "737498657979", environment = "production", requests_per_min = 30, tokens_per_min = 10000 }
    }
  }
  expect_failures = [var.clients]
}

run "deny_fractional_requests" {
  command = plan
  variables {
    clients = {
      invalid = { client_id = "synthetic", account_id = "838547582458", environment = "production", requests_per_min = 1.5, tokens_per_min = 10000 }
    }
  }
  expect_failures = [var.clients]
}

run "deny_fractional_tokens" {
  command = plan
  variables {
    clients = {
      invalid = { client_id = "synthetic", account_id = "838547582458", environment = "production", requests_per_min = 30, tokens_per_min = 10.5 }
    }
  }
  expect_failures = [var.clients]
}

run "deny_wildcard_client" {
  command = plan
  variables {
    clients = {
      invalid = { client_id = "*", account_id = "838547582458", environment = "production", requests_per_min = 30, tokens_per_min = 10000 }
    }
  }
  expect_failures = [var.clients]
}

locals {
  name       = "agentgateway-production"
  account_id = "838547582458"
  region     = "ap-southeast-2"
  models     = concat(keys(var.bedrock_models), var.vertex == null ? [] : sort(tolist(var.vertex.models)), keys(var.model_aliases))
  targets    = var.vertex == null ? ["Bedrock"] : ["Bedrock", "Vertex"]
  actions    = [for target in local.targets : "AgentCore::Action::\"${target}___POST:/v1/chat/completions\""]
  scope      = "principal, action in [${join(", ", local.actions)}], resource == AgentCore::Gateway::\"${aws_bedrockagentcore_gateway.production.gateway_arn}\""
  guardrails = {
    InputContent  = "forbid (${local.scope}) when guardrails { BedrockGuardrails::ContentFilter([\"HATE\", \"VIOLENCE\", \"SEXUAL\", \"MISCONDUCT\"], [\"$.messages[*].content\"]).maxConfidenceScore().greaterThan(decimal(\"${var.guardrail_threshold}\")) };"
    InputAttack   = "forbid (${local.scope}) when guardrails { BedrockGuardrails::PromptAttack([\"PROMPT_INJECTION\", \"JAILBREAK\"], [\"$.messages[*].content\"]).maxConfidenceScore().greaterThan(decimal(\"${var.guardrail_threshold}\")) };"
    OutputContent = "interruptOutput (${local.scope}) when guardrails { BedrockGuardrails::ContentFilter([\"HATE\", \"VIOLENCE\", \"SEXUAL\", \"MISCONDUCT\"], [\"$.choices[*].message.content\"]).maxConfidenceScore().greaterThan(decimal(\"${var.guardrail_threshold}\")) };"
    InputPII      = "redactInput (${local.scope}) when guardrails { BedrockGuardrails::SensitiveInformation([\"EMAIL\", \"PHONE\", \"CREDIT_DEBIT_CARD_NUMBER\", \"AWS_ACCESS_KEY\", \"AWS_SECRET_KEY\"], [\"$.messages[*].content\"]).count() > 0 };"
    OutputPII     = "redactOutput (${local.scope}) when guardrails { BedrockGuardrails::SensitiveInformation([\"EMAIL\", \"PHONE\", \"CREDIT_DEBIT_CARD_NUMBER\", \"AWS_ACCESS_KEY\", \"AWS_SECRET_KEY\"], [\"$.choices[*].message.content\"]).count() > 0 };"
  }
  rate_entries = concat([
    for c in values(var.clients) : {
      dimensions = { "$.context.jwt.client_id" = c.client_id }
      requests   = [{ rate = c.requests_per_min, period = "minute" }]
      tokens     = [{ rate = c.tokens_per_min, period = "minute" }]
    }
    ], [{
      dimensions = { "$.context.jwt.client_id" = "*" }
      requests   = [{ rate = 0, period = "minute" }]
      tokens     = [{ rate = 0, period = "minute" }]
  }])
}

data "archive_file" "control" {
  type        = "zip"
  source_file = "${path.module}/runtime/build/control.mjs"
  output_path = "${path.module}/runtime/build/control.zip"
}

data "archive_file" "vertex" {
  count       = var.vertex == null ? 0 : 1
  type        = "zip"
  source_file = "${path.module}/runtime/build/vertex.mjs"
  output_path = "${path.module}/runtime/build/vertex.zip"
}

resource "aws_iam_role" "gateway" {
  name                 = "${local.name}-runtime"
  permissions_boundary = var.workload_boundary_arn
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:aws:bedrock-agentcore:${local.region}:${local.account_id}:gateway/*" }
      }
    }]
  })
}

resource "aws_bedrockagentcore_policy_engine" "production" {
  name        = "agentgateway_production"
  description = "Shared production model access and prompt/response guardrails"
  lifecycle { prevent_destroy = true }
}

resource "aws_bedrockagentcore_gateway" "production" {
  name            = local.name
  role_arn        = aws_iam_role.gateway.arn
  authorizer_type = "CUSTOM_JWT"
  authorizer_configuration {
    custom_jwt_authorizer {
      discovery_url    = "https://auth.tesserix.app/.well-known/openid-configuration"
      allowed_audience = ["387190457387450503"]
      allowed_clients  = sort([for c in values(var.clients) : c.client_id])
    }
  }
  policy_engine_configuration {
    arn  = aws_bedrockagentcore_policy_engine.production.policy_engine_arn
    mode = "ENFORCE"
  }
  depends_on = [aws_iam_role_policy.gateway]
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = !var.require_vertex || var.vertex != null
      error_message = "Production requires the GCP federation contract. A Bedrock-only bootstrap must explicitly set require_vertex=false."
    }
  }
  # No protocol_type: this is an inference gateway, not an MCP-only gateway.
}

resource "aws_iam_role_policy" "gateway" {
  role = aws_iam_role.gateway.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "EvaluateGatewayPolicies", Effect = "Allow"
        Action   = ["bedrock-agentcore:AuthorizeAction", "bedrock-agentcore:PartiallyAuthorizeActions", "bedrock-agentcore:GetPolicyEngine"]
        Resource = [aws_bedrockagentcore_policy_engine.production.policy_engine_arn]
      },
      {
        Sid       = "ApprovedSydneyModels", Effect = "Allow"
        Action    = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream", "bedrock-mantle:CreateInference", "bedrock-mantle:GetInference"]
        Resource  = sort(distinct(flatten([for arns in values(var.bedrock_models) : tolist(arns)])))
        Condition = { StringEquals = { "aws:RequestedRegion" = local.region } }
      },
      {
        Sid       = "NativeContentChecks", Effect = "Allow", Action = ["bedrock:InvokeGuardrailChecks"], Resource = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = local.region } }
      },
      {
        Sid       = "ReadProviderCatalog", Effect = "Allow", Action = ["bedrock-mantle:ListModels", "bedrock-mantle:GetModel", "bedrock:ListFoundationModels", "bedrock:GetFoundationModel", "bedrock:GetFoundationModelAvailability"], Resource = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = local.region } }
      }
      ], var.vertex == null ? [] : [
      {
        Sid       = "VertexOriginURL", Effect = "Allow", Action = ["lambda:InvokeFunctionUrl"], Resource = aws_lambda_function.vertex[0].arn
        Condition = { StringEquals = { "lambda:FunctionUrlAuthType" = "AWS_IAM" } }
      },
      {
        Sid       = "VertexOriginInvoke", Effect = "Allow", Action = ["lambda:InvokeFunction"], Resource = aws_lambda_function.vertex[0].arn
        Condition = { Bool = { "lambda:InvokedViaFunctionUrl" = "true" } }
      }
    ])
  })
}

resource "aws_bedrockagentcore_gateway_target" "bedrock" {
  name               = "Bedrock"
  gateway_identifier = aws_bedrockagentcore_gateway.production.gateway_id
  target_configuration {
    inference {
      connector {
        source { connector_id = "bedrock-mantle" }
      }
    }
  }
  credential_provider_configuration {
    gateway_iam_role {}
  }
  depends_on = [aws_iam_role_policy.gateway]
}

resource "aws_iam_role" "control" {
  name                 = "${local.name}-control"
  permissions_boundary = var.workload_boundary_arn
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_cloudwatch_log_group" "control" {
  name              = "/aws/lambda/${local.name}-control"
  retention_in_days = var.log_retention_days
}

resource "aws_iam_role_policy" "control" {
  role = aws_iam_role.control.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.control.arn}:*"
      },
      {
        Effect   = "Allow"
        Action   = ["bedrock-agentcore:CreatePolicy", "bedrock-agentcore:UpdatePolicy", "bedrock-agentcore:GetPolicy", "bedrock-agentcore:DeletePolicy", "bedrock-agentcore:GetPolicyEngine"]
        Resource = [aws_bedrockagentcore_policy_engine.production.policy_engine_arn, "${aws_bedrockagentcore_policy_engine.production.policy_engine_arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["bedrock-agentcore:CreateGatewayRateLimit", "bedrock-agentcore:UpdateGatewayRateLimit", "bedrock-agentcore:GetGatewayRateLimit", "bedrock-agentcore:DeleteGatewayRateLimit", "bedrock-agentcore:CreateGatewayRule", "bedrock-agentcore:UpdateGatewayRule", "bedrock-agentcore:DeleteGatewayRule", "bedrock-agentcore:InvokeGateway"]
        Resource = [aws_bedrockagentcore_gateway.production.gateway_arn, "${aws_bedrockagentcore_gateway.production.gateway_arn}/*"]
      }
    ]
  })
}

resource "aws_lambda_function" "control" {
  function_name    = "${local.name}-control"
  role             = aws_iam_role.control.arn
  runtime          = "nodejs24.x"
  handler          = "control.handler"
  architectures    = ["arm64"]
  timeout          = 180
  memory_size      = 256
  filename         = data.archive_file.control.output_path
  source_code_hash = data.archive_file.control.output_base64sha256
  depends_on       = [aws_iam_role_policy.control]
}

resource "aws_cloudformation_stack" "guardrails" {
  for_each = local.guardrails
  name     = "${local.name}-${each.key}"
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = { Policy = {
      Type = "Custom::AgentGatewayPolicy"
      Properties = {
        ServiceToken = aws_lambda_function.control.arn, Kind = "Policy"
        EngineId     = aws_bedrockagentcore_policy_engine.production.policy_engine_id
        Name         = each.key, Statement = each.value
      }
    } }
  })
  depends_on = [aws_bedrockagentcore_gateway_target.bedrock, aws_bedrockagentcore_gateway_target.vertex]
}

resource "aws_cloudformation_stack" "limits" {
  name = "${local.name}-limits"
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = { Limits = {
      Type = "Custom::AgentGatewayRateLimit"
      Properties = {
        ServiceToken = aws_lambda_function.control.arn, Kind = "RateLimit", Name = "Per-client model quota"
        GatewayId    = aws_bedrockagentcore_gateway.production.gateway_id, DimensionKeys = ["$.context.jwt.client_id"], Entries = local.rate_entries
      }
    } }
  })
}

resource "aws_cloudformation_stack" "permit" {
  name = "${local.name}-permit"
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = { Policy = {
      Type = "Custom::AgentGatewayPolicy"
      Properties = {
        ServiceToken = aws_lambda_function.control.arn, Kind = "Policy"
        EngineId     = aws_bedrockagentcore_policy_engine.production.policy_engine_id, Name = "BoundedApprovedModels"
        Statement    = "permit (${local.scope}) when { context.input has model && ${jsonencode(local.models)}.contains(context.input.model) && context.input has max_tokens && context.input.max_tokens > 0 && context.input.max_tokens <= ${var.max_output_tokens} };"
      }
    } }
  })
  # First installation remains deny-by-default until every guardrail and limit exists.
  depends_on = [aws_cloudformation_stack.guardrails, aws_cloudformation_stack.limits]
}

resource "aws_iam_role" "vertex" {
  count                = var.vertex == null ? 0 : 1
  name                 = "${local.name}-vertex"
  permissions_boundary = var.workload_boundary_arn
  assume_role_policy = jsonencode({
    Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_cloudwatch_log_group" "vertex" {
  count             = var.vertex == null ? 0 : 1
  name              = "/aws/lambda/${local.name}-vertex"
  retention_in_days = var.log_retention_days
}

resource "aws_iam_role_policy" "vertex" {
  count = var.vertex == null ? 0 : 1
  role  = aws_iam_role.vertex[0].id
  policy = jsonencode({
    Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.vertex[0].arn}:*" }]
  })
}

resource "aws_lambda_function" "vertex" {
  count                          = var.vertex == null ? 0 : 1
  function_name                  = "${local.name}-vertex"
  role                           = aws_iam_role.vertex[0].arn
  runtime                        = "nodejs24.x"
  handler                        = "vertex.handler"
  architectures                  = ["arm64"]
  timeout                        = 120
  memory_size                    = 256
  reserved_concurrent_executions = 10
  filename                       = data.archive_file.vertex[0].output_path
  source_code_hash               = data.archive_file.vertex[0].output_base64sha256
  environment {
    variables = {
      GCP_PROJECT     = var.vertex.project_id, GCP_WIF_AUDIENCE = var.vertex.wif_audience, GCP_SERVICE_ACCOUNT = var.vertex.service_account
      VERTEX_LOCATION = "australia-southeast1", VERTEX_MODELS = jsonencode(sort(tolist(var.vertex.models))), MAX_OUTPUT_TOKENS = tostring(var.max_output_tokens)
    }
  }
  depends_on = [aws_iam_role_policy.vertex]
}

resource "aws_lambda_function_url" "vertex" {
  count              = var.vertex == null ? 0 : 1
  function_name      = aws_lambda_function.vertex[0].function_name
  authorization_type = "AWS_IAM"
  invoke_mode        = "RESPONSE_STREAM"
}

resource "aws_bedrockagentcore_gateway_target" "vertex" {
  count              = var.vertex == null ? 0 : 1
  name               = "Vertex"
  gateway_identifier = aws_bedrockagentcore_gateway.production.gateway_id
  target_configuration {
    inference {
      provider {
        endpoint = trimsuffix(aws_lambda_function_url.vertex[0].function_url, "/")
        operation {
          path = "/v1/chat/completions"
          dynamic "model" {
            for_each = var.vertex.models
            content { model = model.value }
          }
        }
      }
    }
  }
  credential_provider_configuration {
    gateway_iam_role { service = "lambda" }
  }
  depends_on = [aws_iam_role_policy.gateway]
}

resource "aws_cloudfront_distribution" "gateway" {
  provider        = aws.edge
  enabled         = true
  is_ipv6_enabled = true
  comment         = "Shared production managed model gateway; no response caching"
  aliases         = var.enable_domain ? ["agentgateway.tesserix.app"] : []
  web_acl_id      = local.shared_cloudfront_waf_arn
  origin {
    origin_id   = "managed-gateway"
    domain_name = split("/", aws_bedrockagentcore_gateway.production.gateway_url)[2]
    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 120
    }
  }
  default_cache_behavior {
    target_origin_id           = "managed-gateway"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = "413f1609-f3f8-4c54-bc79-0589f8b5c738"
    origin_request_policy_id   = "b689b0a8-53d0-40ab-baf2-68738e2966ac"
    response_headers_policy_id = "67f7725c-6f97-4210-82d7-5512b31e9d03"
  }
  restrictions {
    geo_restriction { restriction_type = "none" }
  }
  viewer_certificate {
    cloudfront_default_certificate = !var.enable_domain
    acm_certificate_arn            = var.enable_domain ? var.certificate_arn : null
    ssl_support_method             = var.enable_domain ? "sni-only" : null
    minimum_protocol_version       = "TLSv1.2_2021"
  }
  lifecycle {
    precondition {
      condition     = !var.enable_domain || (var.certificate_arn != null && local.shared_cloudfront_waf_arn != null)
      error_message = "Domain activation requires a validated us-east-1 ACM certificate and a CloudFront WAF. DNS cutover is separate."
    }
  }
  depends_on = [aws_cloudformation_stack.permit]
}

resource "aws_ssm_parameter" "contract" {
  for_each = {
    gateway-arn   = aws_bedrockagentcore_gateway.production.gateway_arn
    gateway-url   = aws_bedrockagentcore_gateway.production.gateway_url
    edge-domain   = aws_cloudfront_distribution.gateway.domain_name
    public-url    = var.enable_domain ? "https://agentgateway.tesserix.app" : "https://${aws_cloudfront_distribution.gateway.domain_name}"
    region        = local.region
    issuer        = "https://auth.tesserix.app"
    audience      = "387190457387450503"
    client-policy = jsonencode({ for k, c in var.clients : k => { account_id = c.account_id, environment = c.environment, client_id = c.client_id } })
  }
  name  = "/platform/agentgateway/production/${each.key}"
  type  = "String"
  value = each.value
}

output "consumer_contract" {
  value = { for key, parameter in aws_ssm_parameter.contract : key => nonsensitive(parameter.value) }
}

output "dns_cutover" {
  value = { name = "agentgateway.tesserix.app", type = "CNAME", content = aws_cloudfront_distribution.gateway.domain_name, automatic_cutover = false }
}

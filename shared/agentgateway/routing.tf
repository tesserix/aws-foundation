resource "aws_cloudformation_stack" "routing" {
  for_each = var.model_aliases
  name     = "${local.name}-route-${each.key}"
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = { Route = {
      Type = "Custom::AgentGatewayModelRule"
      Properties = {
        ServiceToken = aws_lambda_function.control.arn, Kind = "ModelRule"
        GatewayId    = aws_bedrockagentcore_gateway.production.gateway_id, Name = each.key
        Priority     = each.value.priority
        Conditions   = [{ matchModels = { anyOf = [{ value = each.key, operator = "StringEquals" }] } }]
        Actions = [{ routeToTarget = {
          staticRoute = merge({ targetName = "Vertex", model = each.value.vertex_model }, var.enable_model_fallback ? {
            fallback = {
              triggerOn                    = { statusCodes = ["429", "503", "504"], errors = ["CONNECTION_ERROR", "FIRST_BYTE_TIMEOUT", "UNROUTABLE"] }
              firstByteTimeoutMilliseconds = 30000
              targetFallback               = [{ targetName = "Bedrock", model = each.value.bedrock_model }]
            }
          } : {})
        } }]
      }
    } }
  })
  depends_on = [aws_cloudformation_stack.guardrails, aws_bedrockagentcore_gateway_target.vertex, aws_bedrockagentcore_gateway_target.bedrock]
}

# Streaming has no resource ARN. Restrict the task to a single operation
# and the same region as the existing Mumbai gateway.
resource "aws_iam_role_policy" "transcription" {
  role = aws_iam_role.task.name
  name = "roamie-live-mumbai"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = ["transcribe:StartStreamTranscription"]
      Effect    = "Allow"
      Resource  = "*"
      Condition = { StringEquals = { "aws:RequestedRegion" = "ap-south-1" } }
    }]
  })
}

resource "aws_lb_listener_rule" "live" {
  listener_arn = aws_lb_listener.tls.arn
  priority     = 13
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.solo.arn
  }
  condition {
    host_header { values = ["agentgateway.tesserix.app"] }
  }
  condition {
    path_pattern { values = ["/v1/roamie/live"] }
  }
  condition {
    http_request_method { values = ["GET"] }
  }
}

resource "aws_appautoscaling_policy" "live" {
  name               = "${local.name}-LiveSockets"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.gateway.resource_id
  scalable_dimension = aws_appautoscaling_target.gateway.scalable_dimension
  service_namespace  = aws_appautoscaling_target.gateway.service_namespace
  target_tracking_scaling_policy_configuration {
    target_value       = 10
    scale_out_cooldown = 30
    scale_in_cooldown  = 300
    customized_metric_specification {
      namespace   = "Tesserix/Gateway"
      metric_name = "LiveSockets"
      statistic   = "Average"
      dimensions {
        name  = "Service"
        value = local.name
      }
    }
  }
}

resource "aws_cloudwatch_dashboard" "roamie" {
  dashboard_name = "Roamie-Mumbai"
  dashboard_body = jsonencode({ widgets = [
    for index, item in [
      { title = "Model attempts and estimated USD (excludes unpriced calls)", query = "stats count(*) as attempts, count(estimatedUsd) as priced, sum(estimatedUsd) as estimatedUSD, sum(billableSeconds) as speechSeconds, sum(inputTokens) as input, sum(outputTokens) as output by operation, model, status" },
      { title = "Recent turns and retries", query = "fields @timestamp, traceId, requestId, operation, model, status, durationMs, estimatedUsd | sort @timestamp desc | limit 100" }
      ] : {
      type = "log", width = 24, height = 8, x = 0, y = index * 8
      properties = {
        title = item.title, region = "ap-south-1", view = "table"
        query = "SOURCE '${aws_cloudwatch_log_group.gateway.name}' | filter actor = 'roamie-api-production' and (event = 'gateway_usage' or (operation in ['chat','recognition'] and ispresent(model))) | ${item.query}"
      }
    }
  ] })
}

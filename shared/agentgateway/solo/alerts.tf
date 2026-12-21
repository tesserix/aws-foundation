locals {
  gateway_alerts = {
    AuthDenied  = { condition = "($.status = 401 || $.status = 403)", threshold = 20 }
    Throttled   = { condition = "$.status = 429", threshold = 10 }
    ServerError = { condition = "$.status >= 500", threshold = 3 }
  }
}

resource "aws_cloudwatch_log_metric_filter" "gateway" {
  for_each       = local.gateway_alerts
  name           = "${local.name}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.gateway.name
  pattern        = "{ $.event = \"gateway\" && ${each.value.condition} }"
  metric_transformation {
    name      = each.key
    namespace = "Platform/AgentGateway"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "gateway" {
  for_each            = local.gateway_alerts
  alarm_name          = "${local.name}-${each.key}"
  namespace           = "Platform/AgentGateway"
  metric_name         = aws_cloudwatch_log_metric_filter.gateway[each.key].metric_transformation[0].name
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = each.value.threshold
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
}

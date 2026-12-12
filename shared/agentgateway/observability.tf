variable "alarm_action_arns" {
  description = "Optional existing approved Sydney SNS topics. Alarms remain visible in CloudWatch when empty; no notification topic or external recipient is created."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for arn in var.alarm_action_arns : can(regex("^arn:aws:sns:ap-southeast-2:838547582458:[a-zA-Z0-9_-]+$", arn))])
    error_message = "Use only approved production-account Sydney notification topics."
  }
}

resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  for_each            = var.vertex == null ? toset(["control"]) : toset(["control", "vertex"])
  alarm_name          = "${local.name}-${each.key}-errors"
  alarm_description   = "Gateway ${each.key} Lambda failures; follow shared/agentgateway/README.md; owner=platform"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = "${local.name}-${each.key}" }
  alarm_actions       = var.alarm_action_arns
  ok_actions          = var.alarm_action_arns
}

resource "aws_cloudwatch_dashboard" "gateway" {
  dashboard_name = local.name
  dashboard_body = jsonencode({ widgets = [
    {
      type = "metric", x = 0, y = 0, width = 12, height = 6
      properties = {
        title = "Vertex adapter errors and throttles", region = local.region, period = 60, stat = "Sum"
        metrics = [
          ["AWS/Lambda", "Errors", "FunctionName", "${local.name}-vertex"],
          ["AWS/Lambda", "Throttles", "FunctionName", "${local.name}-vertex"]
        ]
      }
    },
    {
      type = "metric", x = 12, y = 0, width = 12, height = 6
      properties = {
        title = "Vertex adapter duration and concurrency", region = local.region, period = 60, stat = "Maximum"
        metrics = [
          ["AWS/Lambda", "Duration", "FunctionName", "${local.name}-vertex"],
          ["AWS/Lambda", "ConcurrentExecutions", "FunctionName", "${local.name}-vertex"]
        ]
      }
    },
    {
      type = "metric", x = 0, y = 6, width = 24, height = 6
      properties = {
        title = "Gateway edge errors", region = "us-east-1", period = 60, stat = "Average"
        metrics = [
          ["AWS/CloudFront", "5xxErrorRate", "DistributionId", aws_cloudfront_distribution.gateway.id, "Region", "Global"],
          ["AWS/CloudFront", "4xxErrorRate", "DistributionId", aws_cloudfront_distribution.gateway.id, "Region", "Global"]
        ]
      }
    }
  ] })
}

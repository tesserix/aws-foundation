# An always-reachable shared endpoint. One task trades idle AZ redundancy
# for cost. Raise the floor to two when uninterrupted failover is required.
resource "aws_appautoscaling_target" "gateway" {
  min_capacity       = 1
  max_capacity       = 6
  resource_id        = "service/${aws_ecs_cluster.solo.name}/${aws_ecs_service.solo.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

# Initial budget: 60 requests/minute/target at a 2s mean is ~2 in flight.
# The adapter enforces 4 per client and 16 total per task. Recalibrate
# against provider quotas, duration and throttles after load testing.
resource "aws_appautoscaling_policy" "gateway" {
  for_each = {
    ALBRequestCountPerTarget           = 60
    ECSServiceAverageCPUUtilization    = 55
    ECSServiceAverageMemoryUtilization = 70
  }
  name               = "${local.name}-${each.key}"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.gateway.resource_id
  scalable_dimension = aws_appautoscaling_target.gateway.scalable_dimension
  service_namespace  = aws_appautoscaling_target.gateway.service_namespace
  target_tracking_scaling_policy_configuration {
    target_value       = each.value
    scale_out_cooldown = 30
    scale_in_cooldown  = 300
    predefined_metric_specification {
      predefined_metric_type = each.key
      resource_label         = each.key == "ALBRequestCountPerTarget" ? "${aws_lb.solo.arn_suffix}/${aws_lb_target_group.solo.arn_suffix}" : null
    }
  }
}

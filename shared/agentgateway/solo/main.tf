locals {
  name         = "agentgateway-mumbai"
  model_routes = jsondecode(file("${path.module}/../runtime/models.json"))
  # Enable only after an approved successful Converse probe in the gateway account.
  pawsense_sonnet = false
  camera_profiles = concat([
    "anthropic.claude-haiku-5-5",
    "openai.gpt-5.6-terra",
  ], local.pawsense_sonnet ? ["anthropic.claude-sonnet-5-6"] : [])
  camera_permissions = flatten([for model in local.camera_profiles : [
    {
      Effect    = "Allow"
      Action    = ["bedrock:InvokeModel"]
      Resource  = ["arn:aws:bedrock:ap-south-1:916521377677:inference-profile/in.${model}"]
      Condition = { StringEquals = { "aws:RequestedRegion" = "ap-south-1" } }
    },
    {
      Effect   = "Allow"
      Action   = ["bedrock:InvokeModel"]
      Resource = [for region in ["ap-south-1", "ap-south-2"] : "arn:aws:bedrock:${region}::foundation-model/${model}"]
      Condition = { StringEquals = {
        "aws:RequestedRegion"         = "ap-south-1"
        "bedrock:InferenceProfileArn" = "arn:aws:bedrock:ap-south-1:916521377677:inference-profile/in.${model}"
      } }
    }
  ]])
  trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = "916521377677" }, ArnLike = { "aws:SourceArn" = "arn:aws:ecs:ap-south-1:916521377677:*" } }
    }]
  })
  baseline = replace(replace(replace(replace(file("${path.module}/config.json"), "CLIENT_ID", join("','", values(var.clients))), "BEDROCK_MODEL", var.bedrock_model), "VERTEX_MODEL", var.vertex_model), "BROWSER_APP", var.browser_client_id)
  config = var.console_database == null ? local.baseline : jsonencode(merge(jsondecode(local.baseline), {
    llm              = { for key, value in jsondecode(local.baseline).llm : key => value if key != "models" || !try(var.console_database.models_seeded, false) }
    frontendPolicies = { accessLog = { database = { llm = "metadata", add = { "platform.request_id" = "request.headers['x-request-id']" } } } }
    config = {
      storage            = { mode = "hybrid" }
      database           = { url = "$GATEWAY_DATABASE_URL", maxConnections = 2 }
      logging            = { database = { enabled = true } }
      standardAttributes = { user = "request.headers['x-platform-actor']" }
    }
  }))
  logging = {
    logDriver = "awslogs"
    options = {
      awslogs-group         = aws_cloudwatch_log_group.gateway.name
      awslogs-region        = "ap-south-1"
      awslogs-stream-prefix = "gateway"
    }
  }
}
resource "aws_iam_role" "task" {
  name               = "agentgateway-platform-vertex"
  assume_role_policy = local.trust
}
resource "aws_iam_role_policy" "invoke" {
  role = aws_iam_role.task.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect    = "Allow"
      Action    = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
      Resource  = [for route in local.model_routes : "arn:aws:bedrock:ap-south-1::foundation-model/${route.model}" if route.region == "ap-south-1"]
      Condition = { StringEquals = { "aws:RequestedRegion" = "ap-south-1" } }
      }, {
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = "arn:aws:ssm:ap-south-1:916521377677:parameter${local.blocked_actors}"
    }], local.camera_permissions)
  })
}
# Callers the console's Billing page has cut off (Cut AI, or a client's monthly AI cap). The
# console and the usage collector own the value; the gateway re-reads it every minute and
# answers those callers 403, keeping its last good list if the read fails.
locals { blocked_actors = "/platform/agentgateway/blocked-actors" }
resource "aws_ssm_parameter" "blocked_actors" {
  name  = local.blocked_actors
  type  = "String"
  value = "[]"
  lifecycle { ignore_changes = [value] }
}
resource "aws_cloudwatch_log_group" "gateway" {
  name              = "/ecs/agentgateway-mumbai"
  retention_in_days = 14
}
resource "aws_iam_role" "execution" {
  name               = "agentgateway-platform-ecs-execution"
  assume_role_policy = local.trust
}
resource "aws_iam_role_policy" "pull" {
  role = aws_iam_role.execution.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"], Resource = "arn:aws:ecr:ap-south-1:916521377677:repository/agentgateway-adapter" },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.gateway.arn}:*" }
      ], var.console_database == null ? [] : [
      { Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = var.console_database.secret_arn }
    ])
  })
}
resource "aws_ecs_cluster" "solo" { name = local.name }
resource "aws_ecs_task_definition" "solo" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "512"
  memory                   = "1024"
  runtime_platform {
    cpu_architecture        = "ARM64"
    operating_system_family = "LINUX"
  }
  execution_role_arn = aws_iam_role.execution.arn
  task_role_arn      = aws_iam_role.task.arn
  container_definitions = jsonencode([
    {
      name    = "solo", image = trimspace(file("${path.module}/image.txt")), essential = true,
      user    = "10001:10001", readonlyRootFilesystem = true,
      secrets = var.console_database == null ? [] : [{ name = "GATEWAY_DATABASE_URL", valueFrom = var.console_database.secret_arn }]
      command = ["-c", local.config], logConfiguration = local.logging
    },
    {
      name         = "adapter", image = var.adapter_image, essential = true,
      user         = "1000:1000", readonlyRootFilesystem = true,
      portMappings = [{ containerPort = 8080 }], logConfiguration = local.logging,
      environment = [
        { name = "PAWSENSE_SONNET_56", value = local.pawsense_sonnet ? "enabled" : "disabled" },
        { name = "MACHINE_CLIENTS", value = jsonencode(var.clients) },
        { name = "BLOCKED_ACTORS_PARAMETER", value = local.blocked_actors },
        { name = "BROWSER_APP", value = var.browser_client_id },
        { name = "BEDROCK_MODEL", value = var.bedrock_model },
        { name = "VERTEX_MODEL", value = var.vertex_model },
        { name = "GCP_WIF_AUDIENCE", value = "//iam.googleapis.com/projects/849928263410/locations/global/workloadIdentityPools/agentgateway-platform/providers/aws-platform" },
        { name = "GCP_SERVICE_ACCOUNT", value = "agentgateway-platform@tesseracthub-480811.iam.gserviceaccount.com" }
      ]
    }
  ])
}
resource "aws_ecs_service" "solo" {
  name            = local.name
  cluster         = aws_ecs_cluster.solo.id
  launch_type     = "FARGATE"
  task_definition = aws_ecs_task_definition.solo.arn
  desired_count   = 2

  lifecycle {
    ignore_changes = [desired_count]
  }

  deployment_maximum_percent         = 150
  deployment_minimum_healthy_percent = 100
  wait_for_steady_state              = true
  health_check_grace_period_seconds  = 60
  deployment_circuit_breaker {
    enable   = true
    rollback = false
  }
  network_configuration {
    security_groups  = concat([aws_security_group.tasks.id], var.console_database == null ? [] : [var.console_database.client_sg])
    subnets          = [for k, subnet in aws_subnet.workload : subnet.id if startswith(k, "gateway_")]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.solo.arn
    container_name   = "adapter"
    container_port   = 8080
  }
  depends_on = [aws_route_table_association.workload, aws_wafv2_web_acl_association.edge, aws_lb_listener_rule.chat, aws_iam_role_policy.invoke, aws_iam_role_policy.pull]
}

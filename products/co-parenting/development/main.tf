terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 6.28" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.12.0" }
  }
  backend "s3" {
    bucket              = "helivanta-development-tfstate-737498657979"
    key                 = "products/co-parenting/development/runtime.tfstate"
    region              = "ap-south-1"
    kms_key_id          = "arn:aws:kms:ap-south-1:737498657979:key/3860531c-6fda-4125-bebf-3b0f99582217"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["737498657979"]
  }
}
provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["737498657979"]
  default_tags {
    tags = { product = "co-parenting", environment = "development", managed-by = "terraform", cost-center = "co-parenting", owner = "tesserix", stack = "co-parenting-development" }
  }
}
variable "artifact_directory" { type = string }
variable "enable_api" {
  type    = bool
  default = true
}
locals {
  name   = "co-parenting-development"
  domain = "co-parenting-dev.tesserix.app"
  users  = { alex = "samyak.rout@gmail.com", jordan = "ranjeetSinghKushwaha07@gmail.com" }
}
data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = self.account_id == "737498657979"
      error_message = "Co-parenting development may only deploy to account 737498657979."
    }
  }
}
data "aws_ssm_parameter" "postgres" {
  for_each = toset(["instance-id", "resource-id", "security-group-id"])
  name     = "/platform/postgres/${each.key}"
}
data "aws_db_instance" "shared" {
  db_instance_identifier = data.aws_ssm_parameter.postgres["instance-id"].value
  lifecycle {
    postcondition {
      condition     = self.resource_id == "db-3JVMXNZ43HN2PRVLUOVJWQSAQU" && self.resource_id == data.aws_ssm_parameter.postgres["resource-id"].value && self.engine == "postgres" && !self.publicly_accessible && self.storage_encrypted
      error_message = "Use only the verified encrypted private shared development RDS."
    }
  }
}
locals {
  private_subnets = {
    a = { az = "ap-south-1a", cidr = "10.40.20.0/24" }
    b = { az = "ap-south-1b", cidr = "10.40.21.0/24" }
  }
}
resource "aws_subnet" "private" {
  for_each                = local.private_subnets
  vpc_id                  = "vpc-0bdd0f13b1cb22fdd"
  availability_zone       = each.value.az
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = false
  tags                    = { Name = "${local.name}-private-${each.key}" }
}
resource "aws_route_table" "private" {
  vpc_id = "vpc-0bdd0f13b1cb22fdd"
  tags   = { Name = "${local.name}-private" }
}
resource "aws_route" "nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = "eni-07c348fed89d959ba"
}
resource "aws_route_table_association" "private" {
  for_each       = local.private_subnets
  route_table_id = aws_route_table.private.id
  subnet_id      = aws_subnet.private[each.key].id
}
resource "aws_security_group" "runtime" {
  name        = local.name
  description = "Co-parenting private Lambda clients"
  vpc_id      = "vpc-0bdd0f13b1cb22fdd"
}
resource "aws_vpc_security_group_egress_rule" "https" {
  security_group_id = aws_security_group.runtime.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
resource "aws_vpc_security_group_egress_rule" "postgres" {
  security_group_id            = aws_security_group.runtime.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = data.aws_ssm_parameter.postgres["security-group-id"].value
}
resource "aws_vpc_security_group_ingress_rule" "postgres" {
  security_group_id            = data.aws_ssm_parameter.postgres["security-group-id"].value
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.runtime.id
}
resource "aws_secretsmanager_secret" "database" {
  for_each                = toset(["app", "migrator"])
  name                    = "co-parenting/development/database-${each.key}"
  recovery_window_in_days = 30
  lifecycle { prevent_destroy = true }
}
resource "aws_cognito_user_pool" "users" {
  name                = local.name
  deletion_protection = "ACTIVE"
  username_attributes = ["email"]
  username_configuration { case_sensitive = false }
  auto_verified_attributes = ["email"]
  admin_create_user_config { allow_admin_create_user_only = false }
  lambda_config { pre_sign_up = aws_lambda_function.signup.arn }
  password_policy {
    minimum_length                   = 14
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
  lifecycle { prevent_destroy = true }
}
resource "aws_cognito_user" "pilot" {
  for_each             = local.users
  user_pool_id         = aws_cognito_user_pool.users.id
  username             = each.value
  attributes           = { email = lower(each.value), email_verified = "true" }
  message_action       = "SUPPRESS"
  force_alias_creation = false
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [attributes["identities"], attributes["name"], attributes["picture"]]
  }
}
resource "aws_cognito_user_pool_client" "client" {
  name                                 = local.name
  user_pool_id                         = aws_cognito_user_pool.users.id
  generate_secret                      = false
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email"]
  supported_identity_providers         = var.google_enabled ? ["Google"] : ["COGNITO"]
  callback_urls                        = ["https://${local.domain}/callback"]
  logout_urls                          = ["https://${local.domain}/login"]
  prevent_user_existence_errors        = "ENABLED"
  enable_token_revocation              = true
  access_token_validity                = 5
  id_token_validity                    = 5
  refresh_token_validity               = 1
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH"]
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
  depends_on = [terraform_data.google_provider]
}
resource "aws_cognito_user_pool_domain" "login" {
  domain       = "co-parenting-dev-737498657979"
  user_pool_id = aws_cognito_user_pool.users.id
}
resource "aws_route53_zone" "development" {
  name          = local.domain
  comment       = "Delegate from tesserix.app; co-parenting development only"
  force_destroy = false
  lifecycle { prevent_destroy = true }
}
resource "aws_acm_certificate" "api" {
  domain_name       = local.domain
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
}
resource "aws_route53_record" "validation" {
  zone_id = aws_route53_zone.development.zone_id
  name    = one(aws_acm_certificate.api.domain_validation_options).resource_record_name
  type    = one(aws_acm_certificate.api.domain_validation_options).resource_record_type
  records = [one(aws_acm_certificate.api.domain_validation_options).resource_record_value]
  ttl     = 300
}
resource "aws_acm_certificate_validation" "api" {
  count                   = var.enable_api ? 1 : 0
  certificate_arn         = aws_acm_certificate.api.arn
  validation_record_fqdns = [aws_route53_record.validation.fqdn]
}
locals {
  functions = {
    api     = { timeout = 28, memory = 512, secret = "app", concurrency = 4 }
    migrate = { timeout = 120, memory = 256, secret = "migrator", concurrency = 1 }
  }
}
resource "aws_iam_role" "lambda" {
  for_each           = local.functions
  name               = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.functions
  name              = "/aws/lambda/${local.name}-${each.key}"
  retention_in_days = 1
}
resource "aws_iam_role_policy" "lambda" {
  for_each = local.functions
  role     = aws_iam_role.lambda[each.key].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.lambda[each.key].arn}:*" },
    { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.database[each.value.secret].arn },
    { Effect = "Allow", Action = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets", "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"], Resource = "*" }
  ] })
}
resource "aws_lambda_function" "function" {
  for_each                       = local.functions
  tags                           = { product = "co-parenting", environment = "development", managed-by = "terraform", cost-center = "co-parenting", owner = "tesserix" }
  function_name                  = "${local.name}-${each.key}"
  role                           = aws_iam_role.lambda[each.key].arn
  runtime                        = "provided.al2023"
  architectures                  = ["arm64"]
  handler                        = "bootstrap"
  filename                       = "${var.artifact_directory}/${each.key}.zip"
  source_code_hash               = filebase64sha256("${var.artifact_directory}/${each.key}.zip")
  timeout                        = each.value.timeout
  memory_size                    = each.value.memory
  reserved_concurrent_executions = each.value.concurrency
  publish                        = true
  lifecycle { ignore_changes = [filename, source_code_hash] }
  vpc_config {
    subnet_ids         = [for subnet in aws_subnet.private : subnet.id]
    security_group_ids = [aws_security_group.runtime.id]
  }
  environment {
    variables = merge({ DATABASE_SECRET_ARN = aws_secretsmanager_secret.database[each.value.secret].arn }, each.key == "api" ? {
      BASE_URL              = "https://${local.domain}"
      COGNITO_ISSUER        = "https://cognito-idp.ap-south-1.amazonaws.com/${aws_cognito_user_pool.users.id}"
      COGNITO_CLIENT_ID     = aws_cognito_user_pool_client.client.id
      APP_COGNITO_CLIENT_ID = aws_cognito_user_pool_client.app.id
      DOCS_SUBJECT_EMAILS   = jsonencode({ for actor, user in aws_cognito_user.pilot : user.sub => lower(local.users[actor]) })
      FILES_BUCKET          = aws_s3_bucket.files.id
      COGNITO_DOMAIN        = local.auth_url
      SUBJECT_ACTORS        = jsonencode({ for actor, user in aws_cognito_user.pilot : user.sub => actor })
      } : {}, each.key == "api" && local.files_cdn ? {
      FILES_CDN_DOMAIN         = aws_cloudfront_distribution.files[0].domain_name
      FILES_CDN_KEY_ID         = aws_cloudfront_public_key.files[0].id
      FILES_CDN_KEY_SECRET_ARN = aws_secretsmanager_secret.files_cdn_key[0].arn
      } : {}, each.key == "api" && var.enable_calendar ? {
      CALENDAR_SECRET_ARN = aws_secretsmanager_secret.google_oauth.arn
    } : {})
  }
  depends_on = [aws_iam_role_policy.lambda, aws_cloudwatch_log_group.lambda, aws_iam_role_policy.calendar]
}
resource "aws_apigatewayv2_api" "api" {
  count                        = var.enable_api ? 1 : 0
  name                         = local.name
  protocol_type                = "HTTP"
  disable_execute_api_endpoint = true
}
resource "aws_apigatewayv2_integration" "lambda" {
  count                  = var.enable_api ? 1 : 0
  api_id                 = aws_apigatewayv2_api.api[0].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.function["api"].invoke_arn
  payload_format_version = "2.0"
  timeout_milliseconds   = 29000
}
resource "aws_apigatewayv2_route" "all" {
  count     = var.enable_api ? 1 : 0
  api_id    = aws_apigatewayv2_api.api[0].id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.lambda[0].id}"
}
resource "aws_apigatewayv2_stage" "development" {
  count       = var.enable_api ? 1 : 0
  api_id      = aws_apigatewayv2_api.api[0].id
  name        = "$default"
  auto_deploy = true
  default_route_settings {
    throttling_burst_limit = 10
    throttling_rate_limit  = 5
  }
}
resource "aws_lambda_permission" "gateway" {
  count         = var.enable_api ? 1 : 0
  statement_id  = "DevelopmentGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.function["api"].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api[0].execution_arn}/*/*"
}
resource "aws_apigatewayv2_domain_name" "api" {
  count       = var.enable_api ? 1 : 0
  domain_name = local.domain
  domain_name_configuration {
    certificate_arn = aws_acm_certificate_validation.api[0].certificate_arn
    endpoint_type   = "REGIONAL"
    security_policy = "TLS_1_2"
  }
}
resource "aws_apigatewayv2_api_mapping" "api" {
  count       = var.enable_api ? 1 : 0
  api_id      = aws_apigatewayv2_api.api[0].id
  domain_name = aws_apigatewayv2_domain_name.api[0].id
  stage       = aws_apigatewayv2_stage.development[0].id
}
resource "aws_route53_record" "api" {
  for_each = var.enable_api ? toset(["A"]) : toset([])
  zone_id  = aws_route53_zone.development.zone_id
  name     = local.domain
  type     = each.key
  alias {
    name                   = aws_apigatewayv2_domain_name.api[0].domain_name_configuration[0].target_domain_name
    zone_id                = aws_apigatewayv2_domain_name.api[0].domain_name_configuration[0].hosted_zone_id
    evaluate_target_health = false
  }
}
output "delegation_name_servers" { value = sort(aws_route53_zone.development.name_servers) }
output "database_secret_arns" { value = { for key, secret in aws_secretsmanager_secret.database : key => secret.arn } }
output "mobile_config" {
  value = {
    EXPO_PUBLIC_API_URL           = "https://${local.domain}"
    EXPO_PUBLIC_COGNITO_ISSUER    = "https://cognito-idp.ap-south-1.amazonaws.com/${aws_cognito_user_pool.users.id}"
    EXPO_PUBLIC_COGNITO_CLIENT_ID = aws_cognito_user_pool_client.app.id
    EXPO_PUBLIC_COGNITO_DOMAIN    = local.auth_url
  }
}

resource "aws_iam_role" "github" {
  name = "co-parenting-development-deploy"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Principal = { Federated = "arn:aws:iam::737498657979:oidc-provider/token.actions.githubusercontent.com" }, Action = "sts:AssumeRoleWithWebIdentity", Condition = {
      StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com", "token.actions.githubusercontent.com:sub" = "repo:kushwaha-samyak@367607038/co-parenting@1491954692:environment:development" }
    }
  }] })
}
resource "aws_iam_role_policy" "github" {
  role = aws_iam_role.github.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["lambda:UpdateFunctionCode", "lambda:GetFunction", "lambda:GetFunctionConfiguration"], Resource = concat([for f in aws_lambda_function.function : f.arn], [aws_lambda_function.signup.arn, aws_lambda_function.delivery.arn, aws_lambda_function.workflow_start.arn]) },
    { Effect = "Allow", Action = ["lambda:InvokeFunction"], Resource = aws_lambda_function.function["migrate"].arn }
  ] })
}
output "user_pool_id" { value = aws_cognito_user_pool.users.id }

resource "aws_ssm_parameter" "connection_budget" {
  name  = "/platform/postgres/clients/co-parenting/connection-budget"
  type  = "String"
  value = "8"
}

provider "cloudflare" {}
resource "cloudflare_dns_record" "delegation" {
  for_each = toset(["0", "1", "2", "3"])
  zone_id  = "5db381ab8d920d8f48f40b1b950beb79"
  name     = local.domain
  type     = "NS"
  content  = sort(aws_route53_zone.development.name_servers)[tonumber(each.key)]
  ttl      = 3600
  proxied  = false
  lifecycle { prevent_destroy = true }
}

resource "aws_secretsmanager_secret" "google_oauth" {
  name                    = "co-parenting/development/google-oauth"
  recovery_window_in_days = 30
  lifecycle { prevent_destroy = true }
}

variable "google_enabled" {
  type    = bool
  default = true
}
variable "google_credential_version" {
  type    = string
  default = "5ab2a646-153c-498b-aead-fd28f7b68746"
}
resource "aws_s3_bucket" "files" {
  bucket        = "co-parenting-development-files-737498657979"
  force_destroy = false
  lifecycle { prevent_destroy = true }
}
resource "aws_s3_bucket_public_access_block" "files" {
  bucket                  = aws_s3_bucket.files.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_ownership_controls" "files" {
  bucket = aws_s3_bucket.files.id
  rule { object_ownership = "BucketOwnerEnforced" }
}
resource "aws_s3_bucket_versioning" "files" {
  bucket = aws_s3_bucket.files.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "files" {
  bucket = aws_s3_bucket.files.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_policy" "files" {
  bucket = aws_s3_bucket.files.id
  policy = jsonencode({ Version = "2012-10-17", Statement = concat([
    { Sid = "RequireTLS", Effect = "Deny", Principal = "*", Action = "s3:*", Resource = [aws_s3_bucket.files.arn, "${aws_s3_bucket.files.arn}/*"], Condition = { Bool = { "aws:SecureTransport" = "false" } } },
    { Sid = "RequireEncryption", Effect = "Deny", Principal = "*", Action = "s3:PutObject", Resource = "${aws_s3_bucket.files.arn}/*", Condition = { StringNotEquals = { "s3:x-amz-server-side-encryption" = "AES256" } } }
    ], local.files_cdn ? [
    { Sid = "AllowCloudFrontRead", Effect = "Allow", Principal = { Service = "cloudfront.amazonaws.com" }, Action = "s3:GetObject", Resource = "${aws_s3_bucket.files.arn}/groups/*/files/*", Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.files[0].arn } } }
  ] : []) })
}
resource "aws_s3_bucket_cors_configuration" "files" {
  bucket = aws_s3_bucket.files.id
  cors_rule {
    allowed_methods = ["GET", "PUT", "HEAD"]
    allowed_origins = ["https://${local.domain}"]
    allowed_headers = ["*"]
    expose_headers  = ["ETag", "x-amz-checksum-sha256"]
    max_age_seconds = 300
  }
}
resource "aws_iam_role_policy" "api_files" {
  role   = aws_iam_role.lambda["api"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = concat([{ Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject"], Resource = "${aws_s3_bucket.files.arn}/groups/*/files/*" }], local.files_cdn ? [{ Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.files_cdn_key[0].arn }] : []) })
}
resource "aws_vpc_endpoint_route_table_association" "s3" {
  vpc_endpoint_id = "vpce-0e182118951d570a6"
  route_table_id  = aws_route_table.private.id
}
resource "aws_iam_role" "signup" {
  name               = "${local.name}-google-signup"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_cloudwatch_log_group" "signup" {
  name              = "/aws/lambda/${local.name}-google-signup"
  retention_in_days = 1
}
resource "aws_iam_role_policy" "signup_runtime" {
  role = aws_iam_role.signup.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.signup.arn}:*" },
    { Effect = "Allow", Action = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets", "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"], Resource = "*" }
  ] })
}
resource "aws_lambda_function" "signup" {
  function_name                  = "${local.name}-google-signup"
  role                           = aws_iam_role.signup.arn
  runtime                        = "provided.al2023"
  architectures                  = ["arm64"]
  handler                        = "bootstrap"
  filename                       = "${var.artifact_directory}/signup.zip"
  source_code_hash               = filebase64sha256("${var.artifact_directory}/signup.zip")
  timeout                        = 5
  memory_size                    = 256
  reserved_concurrent_executions = 2
  publish                        = true
  lifecycle { ignore_changes = [filename, source_code_hash] }
  vpc_config {
    subnet_ids         = [for subnet in aws_subnet.private : subnet.id]
    security_group_ids = [aws_security_group.runtime.id]
  }
  environment { variables = { LINK_EMAILS = jsonencode({ for email in values(local.users) : lower(email) => true }) } }
  depends_on = [aws_iam_role_policy.signup_runtime, aws_cloudwatch_log_group.signup]
}
resource "aws_iam_role_policy" "signup_link" {
  role   = aws_iam_role.signup.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["cognito-idp:AdminGetUser", "cognito-idp:AdminLinkProviderForUser"], Resource = aws_cognito_user_pool.users.arn }] })
}
resource "aws_lambda_permission" "signup" {
  statement_id   = "CognitoGoogleSignup"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.signup.function_name
  principal      = "cognito-idp.amazonaws.com"
  source_account = "737498657979"
  source_arn     = aws_cognito_user_pool.users.arn
}
resource "terraform_data" "google_provider" {
  count            = var.google_enabled ? 1 : 0
  triggers_replace = [filesha256("${path.module}/../../../scripts/configure-co-parenting-google.py"), var.google_credential_version]
  provisioner "local-exec" {
    command = "python3 ${path.module}/../../../scripts/configure-co-parenting-google.py --pool ${aws_cognito_user_pool.users.id} --secret ${aws_secretsmanager_secret.google_oauth.arn} --version ${var.google_credential_version}"
  }
  depends_on = [aws_iam_role_policy.signup_link, aws_lambda_permission.signup]
}
resource "aws_cognito_user_pool_client" "app" {
  name                                 = "${local.name}-mobile"
  user_pool_id                         = aws_cognito_user_pool.users.id
  generate_secret                      = false
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  supported_identity_providers         = var.google_enabled ? ["Google"] : ["COGNITO"]
  callback_urls                        = ["commonground://auth"]
  logout_urls                          = ["commonground://auth"]
  prevent_user_existence_errors        = "ENABLED"
  enable_token_revocation              = true
  access_token_validity                = 5
  id_token_validity                    = 5
  refresh_token_validity               = 3650
  explicit_auth_flows                  = []
  refresh_token_rotation {
    feature                    = "ENABLED"
    retry_grace_period_seconds = 60
  }
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
  depends_on = [terraform_data.google_provider]
}

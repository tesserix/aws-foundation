mock_provider "aws" {
  alias = "auth_certificate"
  mock_resource "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:737498657979:certificate/22222222-2222-2222-2222-222222222222", domain_validation_options = [{ domain_name = "auth.co-parenting-dev.tesserix.app", resource_record_name = "_validation.auth.co-parenting-dev.tesserix.app", resource_record_type = "CNAME", resource_record_value = "validation.acm-validations.aws" }] }
  }
  mock_resource "aws_acm_certificate_validation" { defaults = { certificate_arn = "arn:aws:acm:us-east-1:737498657979:certificate/22222222-2222-2222-2222-222222222222" } }
}
mock_provider "cloudflare" {}
mock_provider "aws" {
  mock_resource "aws_sns_topic" { defaults = { arn = "arn:aws:sns:ap-south-1:737498657979:co-parenting-development-events.fifo" } }
  mock_resource "aws_sqs_queue" { defaults = { arn = "arn:aws:sqs:ap-south-1:737498657979:co-parenting-development-events.fifo" } }
  mock_resource "aws_cloudwatch_event_rule" { defaults = { arn = "arn:aws:events:ap-south-1:737498657979:rule/co-parenting-development-events" } }

  mock_resource "aws_cognito_user_pool" { defaults = { arn = "arn:aws:cognito-idp:ap-south-1:737498657979:userpool/ap-south-1_test" } }
  mock_resource "aws_cloudfront_distribution" { defaults = { arn = "arn:aws:cloudfront::737498657979:distribution/E2TESTDIST", domain_name = "d111111abcdef8.cloudfront.net" } }
  mock_resource "aws_s3_bucket" { defaults = { arn = "arn:aws:s3:::co-parenting-development-files-737498657979" } }
  mock_resource "aws_acm_certificate_validation" { defaults = { certificate_arn = "arn:aws:acm:ap-south-1:737498657979:certificate/11111111-1111-1111-1111-111111111111" } }

  mock_resource "aws_route53_zone" { defaults = { name_servers = ["ns-1.example.net", "ns-2.example.net", "ns-3.example.net", "ns-4.example.net"] } }

  mock_resource "aws_iam_role" { defaults = { arn = "arn:aws:iam::737498657979:role/co-parenting-development-test" } }
  mock_resource "aws_lambda_function" { defaults = { arn = "arn:aws:lambda:ap-south-1:737498657979:function:co-parenting-development-test" } }
  mock_resource "aws_secretsmanager_secret" { defaults = { arn = "arn:aws:secretsmanager:ap-south-1:737498657979:secret:co-parenting/development/test-Abc123" } }
  mock_resource "aws_cloudwatch_log_group" { defaults = { arn = "arn:aws:logs:ap-south-1:737498657979:log-group:/aws/lambda/co-parenting-development-test" } }

  mock_resource "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:ap-south-1:737498657979:certificate/11111111-1111-1111-1111-111111111111", domain_validation_options = [{ domain_name = "co-parenting-dev.tesserix.app", resource_record_name = "_validation.co-parenting-dev.tesserix.app", resource_record_type = "CNAME", resource_record_value = "validation.acm-validations.aws" }] }
  }
}
override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "737498657979" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["instance-id"]
  values = { value = "development-shared-postgres" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["resource-id"]
  values = { value = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU" }
}
override_data {
  target = data.aws_ssm_parameter.postgres["security-group-id"]
  values = { value = "sg-037df605d505c5856" }
}
override_data {
  target = data.aws_db_instance.shared
  values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", engine = "postgres", publicly_accessible = false, storage_encrypted = true }
}
override_resource {
  target = aws_cognito_user.pilot["alex"]
  values = { sub = "samyak-subject" }
}
override_resource {
  target = aws_cognito_user.pilot["jordan"]
  values = { sub = "ranjeet-subject" }
}
variables {
  artifact_directory = "tests/fixtures"
  enable_api         = false
  enable_calendar    = false
  google_enabled     = false
}
run "private_pilot" {
  command = apply
  assert {
    condition     = length(cloudflare_dns_record.delegation) == 4 && alltrue([for record in cloudflare_dns_record.delegation : record.zone_id == "5db381ab8d920d8f48f40b1b950beb79" && record.name == "co-parenting-dev.tesserix.app" && record.type == "NS" && !record.proxied && contains(aws_route53_zone.development.name_servers, record.content)])
    error_message = "Delegate only the exact development hostname to its own Route53 zone."
  }
  assert {
    condition     = length(aws_subnet.private) == 2 && alltrue([for s in aws_subnet.private : s.vpc_id == "vpc-0bdd0f13b1cb22fdd" && !s.map_public_ip_on_launch && contains(["10.40.20.0/24", "10.40.21.0/24"], s.cidr_block)])
    error_message = "Use dedicated private product subnets in the existing shared VPC."
  }
  assert {
    condition     = length(aws_apigatewayv2_api.api) == 0 && length(aws_cognito_user.pilot) == 2 && aws_cognito_user_pool.users.lambda_config[0].pre_sign_up == aws_lambda_function.signup.arn
    error_message = "No public API until database and delegated TLS are ready; no self-registration."
  }
  assert {
    condition     = aws_lambda_function.function["api"].reserved_concurrent_executions == 4 && aws_lambda_function.function["migrate"].reserved_concurrent_executions == 1
    error_message = "Allow parallel Swagger assets while keeping migration concurrency bounded."
  }
  assert {
    condition     = aws_lambda_function.function["api"].environment[0].variables.SUBJECT_ACTORS == jsonencode({ "samyak-subject" = "alex", "ranjeet-subject" = "jordan" })
    error_message = "Bind only the exact provisioned Cognito subjects."
  }
  assert {
    condition     = alltrue([for f in aws_lambda_function.function : f.tags["product"] == "co-parenting" && f.tags["environment"] == "development" && f.tags["cost-center"] == "co-parenting"])
    error_message = "All billed runtime resources need product/environment/cost tags."
  }
}
run "development_logs_are_short_lived" {
  command = plan
  assert {
    condition     = alltrue([for g in aws_cloudwatch_log_group.lambda : g.retention_in_days == 1]) && aws_cloudwatch_log_group.signup.retention_in_days == 1
    error_message = "Development Lambda logs keep one day to control cost."
  }
}
run "wrong_account_rejected" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "911999999999" }
  }
  expect_failures = [data.aws_caller_identity.current]
}
run "public_rds_rejected" {
  command = plan
  override_data {
    target = data.aws_db_instance.shared
    values = { resource_id = "db-3JVMXNZ43HN2PRVLUOVJWQSAQU", engine = "postgres", publicly_accessible = true, storage_encrypted = true }
  }
  expect_failures = [data.aws_db_instance.shared]
}
run "hosted_entry_has_no_execute_api_bypass" {
  command = plan
  variables { enable_api = true }
  assert {
    condition     = aws_apigatewayv2_api.api[0].disable_execute_api_endpoint && aws_apigatewayv2_domain_name.api[0].domain_name == "co-parenting-dev.tesserix.app" && aws_apigatewayv2_domain_name.api[0].domain_name_configuration[0].security_policy == "TLS_1_2"
    error_message = "Expose only the requested TLS hostname; disable the alternate execute-api endpoint."
  }
}
run "google_only_clients_and_private_storage" {
  command = plan
  variables { google_enabled = true }
  assert {
    condition     = aws_cognito_user_pool_client.client.supported_identity_providers == toset(["Google"]) && aws_cognito_user_pool_client.app.supported_identity_providers == toset(["Google"]) && length(aws_cognito_user_pool_client.app.explicit_auth_flows) == 0 && aws_cognito_user_pool_client.app.refresh_token_rotation[0].feature == "ENABLED"
    error_message = "Both clients must use Google only, with no native password/SRP sign-in flows."
  }
  assert {
    condition     = aws_cognito_user_pool_client.client.callback_urls == toset(["https://co-parenting-dev.tesserix.app/callback"]) && aws_cognito_user_pool_client.app.callback_urls == toset(["commonground://auth"])
    error_message = "Keep documentation and native-app OAuth callbacks separate."
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.files.block_public_acls && aws_s3_bucket_public_access_block.files.block_public_policy && aws_s3_bucket_public_access_block.files.ignore_public_acls && aws_s3_bucket_public_access_block.files.restrict_public_buckets && aws_s3_bucket.files.force_destroy == false
    error_message = "Files must remain private and protected from product-stack deletion."
  }
}
run "deployment_trust_uses_immutable_repository_subject" {
  command = plan
  assert {
    condition     = jsondecode(aws_iam_role.github.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:kushwaha-samyak@367607038/co-parenting@1491954692:environment:development"
    error_message = "Trust only this immutable repository identity in its development environment."
  }
}

run "clean_auth_domain_switch_is_explicit" {
  command = plan
  variables { use_custom_auth_domain = true }
  assert {
    condition     = aws_cognito_user_pool_domain.auth.domain == "auth.co-parenting-dev.tesserix.app" && aws_cognito_user_pool_domain.login.domain == "co-parenting-dev-737498657979" && aws_lambda_function.function["api"].environment[0].variables.COGNITO_DOMAIN == "https://auth.co-parenting-dev.tesserix.app" && aws_route53_record.auth.name == "auth.co-parenting-dev.tesserix.app"
    error_message = "Use the dedicated branded auth domain and preserve the prefix domain during cutover."
  }
}

run "files_cdn_can_be_switched_off" {
  command = plan
  variables { files_cdn_public_key = "" }
  assert {
    condition     = length(aws_cloudfront_distribution.files) == 0 && !contains(keys(aws_lambda_function.function["api"].environment[0].variables), "FILES_CDN_DOMAIN")
    error_message = "Without a public key the API keeps signing direct S3 URLs."
  }
}
run "files_cdn_serves_only_signed_reads_from_the_private_bucket" {
  command = apply
  assert {
    condition     = aws_cloudfront_distribution.files[0].default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https" && toset(aws_cloudfront_distribution.files[0].default_cache_behavior[0].allowed_methods) == toset(["GET", "HEAD"]) && length(aws_cloudfront_distribution.files[0].default_cache_behavior[0].trusted_key_groups) == 1
    error_message = "CloudFront must be read-only, HTTPS-only and require a signed URL from the trusted key group."
  }
  assert {
    condition     = aws_cloudfront_origin_access_control.files[0].signing_behavior == "always" && aws_cloudfront_origin_access_control.files[0].origin_access_control_origin_type == "s3"
    error_message = "CloudFront must reach the private bucket only through origin access control."
  }
  assert {
    condition     = toset(aws_cloudfront_cache_policy.files[0].parameters_in_cache_key_and_forwarded_to_origin[0].query_strings_config[0].query_strings[0].items) == toset(["response-content-disposition"]) && aws_cloudfront_cache_policy.files[0].parameters_in_cache_key_and_forwarded_to_origin[0].query_strings_config[0].query_string_behavior == "whitelist"
    error_message = "Only the response disposition may vary the cache key; signature parameters must not."
  }
  assert {
    condition     = length([for s in jsondecode(aws_s3_bucket_policy.files.policy).Statement : s if s.Sid == "AllowCloudFrontRead" && s.Principal.Service == "cloudfront.amazonaws.com" && s.Resource == "arn:aws:s3:::co-parenting-development-files-737498657979/groups/*/files/*" && s.Condition.StringEquals["AWS:SourceArn"] == "arn:aws:cloudfront::737498657979:distribution/E2TESTDIST"]) == 1
    error_message = "Only this distribution may read the file prefix."
  }
  assert {
    condition     = aws_lambda_function.function["api"].environment[0].variables.FILES_CDN_DOMAIN == "d111111abcdef8.cloudfront.net" && aws_lambda_function.function["api"].environment[0].variables.FILES_CDN_KEY_ID != "" && aws_lambda_function.function["api"].environment[0].variables.FILES_CDN_KEY_SECRET_ARN != ""
    error_message = "The API must receive all three CDN settings together."
  }
}

run "calendar_disabled_has_no_new_access" {
  command = plan
  assert {
    condition     = length(aws_iam_role_policy.calendar) == 0 && !contains(keys(aws_lambda_function.function["api"].environment[0].variables), "CALENDAR_SECRET_ARN") && !contains(keys(aws_lambda_function.delivery.environment[0].variables), "CALENDAR_SECRET_ARN")
    error_message = "Calendar stays unavailable until migration and provider configuration are ready."
  }
}
run "calendar_enabled_preserves_existing_delivery_and_limits_secret_reads" {
  command = apply
  variables { enable_calendar = true }
  assert {
    condition     = toset(keys(aws_iam_role_policy.calendar)) == toset(["api", "delivery"]) && alltrue([for policy in aws_iam_role_policy.calendar : jsondecode(policy.policy).Statement[0].Action == ["secretsmanager:GetSecretValue"] && jsondecode(policy.policy).Statement[0].Resource == aws_secretsmanager_secret.google_oauth.arn])
    error_message = "Only API and delivery receive read access to the exact existing Google credential secret."
  }
  assert {
    condition     = aws_lambda_function.function["api"].environment[0].variables.CALENDAR_SECRET_ARN == aws_secretsmanager_secret.google_oauth.arn && aws_lambda_function.delivery.environment[0].variables.CALENDAR_SECRET_ARN == aws_secretsmanager_secret.google_oauth.arn && aws_lambda_function.delivery.environment[0].variables.BASE_URL == "https://co-parenting-dev.tesserix.app" && aws_lambda_function.delivery.environment[0].variables.EMAIL_SECRET_ARN == aws_secretsmanager_secret.email.arn && !contains(keys(aws_lambda_function.function["migrate"].environment[0].variables), "CALENDAR_SECRET_ARN")
    error_message = "Wire both calendar runtimes, preserve email and exclude the migrator."
  }
}

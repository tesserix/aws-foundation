# Cognito custom domains terminate at CloudFront and require an ACM certificate
# in us-east-1, while the user pool and all application runtime stay in Mumbai.
provider "aws" {
  alias               = "auth_certificate"
  region              = "us-east-1"
  allowed_account_ids = ["737498657979"]
  default_tags {
    tags = { product = "co-parenting", environment = "development", managed-by = "terraform", cost-center = "co-parenting", owner = "tesserix", stack = "co-parenting-development" }
  }
}
variable "use_custom_auth_domain" {
  type    = bool
  default = false
}
locals {
  auth_domain = "auth.${local.domain}"
  auth_url    = var.use_custom_auth_domain ? "https://${local.auth_domain}" : "https://${aws_cognito_user_pool_domain.login.domain}.auth.ap-south-1.amazoncognito.com"
}
resource "aws_acm_certificate" "auth" {
  provider          = aws.auth_certificate
  domain_name       = local.auth_domain
  validation_method = "DNS"
  lifecycle { create_before_destroy = true }
}
resource "aws_route53_record" "auth_validation" {
  zone_id = aws_route53_zone.development.zone_id
  name    = one(aws_acm_certificate.auth.domain_validation_options).resource_record_name
  type    = one(aws_acm_certificate.auth.domain_validation_options).resource_record_type
  records = [one(aws_acm_certificate.auth.domain_validation_options).resource_record_value]
  ttl     = 300
}
resource "aws_acm_certificate_validation" "auth" {
  provider                = aws.auth_certificate
  certificate_arn         = aws_acm_certificate.auth.arn
  validation_record_fqdns = [aws_route53_record.auth_validation.fqdn]
}
resource "aws_cognito_user_pool_domain" "auth" {
  domain                = local.auth_domain
  user_pool_id          = aws_cognito_user_pool.users.id
  certificate_arn       = aws_acm_certificate_validation.auth.certificate_arn
  managed_login_version = 1
  lifecycle { prevent_destroy = true }
}
resource "aws_route53_record" "auth" {
  zone_id = aws_route53_zone.development.zone_id
  name    = local.auth_domain
  type    = "A"
  alias {
    name                   = aws_cognito_user_pool_domain.auth.cloudfront_distribution
    zone_id                = aws_cognito_user_pool_domain.auth.cloudfront_distribution_zone_id
    evaluate_target_health = false
  }
}
output "authentication_url" { value = local.auth_url }
output "google_custom_callback" { value = "https://${local.auth_domain}/oauth2/idpresponse" }

variable "files_cdn_public_key" {
  type        = string
  default     = ""
  description = "PEM public half of the CloudFront signing key; empty keeps file reads on direct S3 URLs."
}
locals {
  files_cdn = var.files_cdn_public_key != ""
  tags      = { product = "co-parenting", environment = "development", managed-by = "terraform", cost-center = "co-parenting", owner = "tesserix" }
}
resource "aws_secretsmanager_secret" "files_cdn_key" {
  count                   = local.files_cdn ? 1 : 0
  name                    = "co-parenting/development/files-cdn-signing-key"
  description             = "CloudFront signing private key; value is ingested outside Terraform so it never enters state."
  recovery_window_in_days = 7
  tags                    = local.tags
}
resource "aws_cloudfront_public_key" "files" {
  count       = local.files_cdn ? 1 : 0
  name        = "${local.name}-files"
  encoded_key = var.files_cdn_public_key
}
resource "aws_cloudfront_key_group" "files" {
  count = local.files_cdn ? 1 : 0
  name  = "${local.name}-files"
  items = [aws_cloudfront_public_key.files[0].id]
}
resource "aws_cloudfront_origin_access_control" "files" {
  count                             = local.files_cdn ? 1 : 0
  name                              = "${local.name}-files"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}
resource "aws_cloudfront_cache_policy" "files" {
  count       = local.files_cdn ? 1 : 0
  name        = "${local.name}-files"
  min_ttl     = 0
  default_ttl = 86400
  max_ttl     = 31536000
  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_gzip = true
    cookies_config { cookie_behavior = "none" }
    headers_config { header_behavior = "none" }
    query_strings_config {
      query_string_behavior = "whitelist"
      query_strings { items = ["response-content-disposition"] }
    }
  }
}
resource "aws_cloudfront_distribution" "files" {
  count           = local.files_cdn ? 1 : 0
  enabled         = true
  comment         = "${local.name} private files"
  price_class     = "PriceClass_100"
  http_version    = "http2and3"
  is_ipv6_enabled = true
  tags            = local.tags
  origin {
    origin_id                = "files"
    domain_name              = aws_s3_bucket.files.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.files[0].id
  }
  default_cache_behavior {
    target_origin_id       = "files"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = aws_cloudfront_cache_policy.files[0].id
    trusted_key_groups     = [aws_cloudfront_key_group.files[0].id]
  }
  restrictions {
    geo_restriction { restriction_type = "none" }
  }
  viewer_certificate { cloudfront_default_certificate = true }
}

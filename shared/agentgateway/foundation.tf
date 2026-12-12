data "aws_ssm_parameter" "cloudfront_waf" {
  count           = var.web_acl_arn == null ? 1 : 0
  provider        = aws.foundation
  name            = "/platform/waf/cloudfront-web-acl-arn"
  with_decryption = false
  lifecycle {
    postcondition {
      condition     = self.type == "String" && can(regex("^arn:aws:wafv2:us-east-1:838547582458:global/webacl/", self.value))
      error_message = "Foundation's WAF contract must be non-secret production CloudFront metadata."
    }
  }
}

locals {
  shared_cloudfront_waf_arn = var.web_acl_arn == null ? nonsensitive(data.aws_ssm_parameter.cloudfront_waf[0].value) : var.web_acl_arn
}

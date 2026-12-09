# Edge ACL for the platform account's CloudFront distributions (console), same rules as ../prod.
# The stack attaches it from SSM (Mumbai): /platform/waf/cloudfront-web-acl-arn -> webAclId.
# shortcut: no Cognito ACL; the staff pool has a handful of users. Copy ../prod's if it goes public.
# Starts in count mode (var.waf_block = false): read the sampled requests in the console for a
# while after cutover, then flip to block. No logging configuration on purpose (see versions.tf).

locals {
  # Managed rule groups: count-only until waf_block, then each group's own actions.
  edge_managed = {
    AWSManagedRulesAmazonIpReputationList = 10
    AWSManagedRulesKnownBadInputsRuleSet  = 20
    AWSManagedRulesCommonRuleSet          = 30
  }
  rate_action = var.waf_block ? "block" : "count"
}

resource "aws_wafv2_web_acl" "cloudfront" {
  provider    = aws.us_east_1
  name        = "platform-cloudfront"
  description = "Edge ACL for platform account CloudFront distributions"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = local.edge_managed
    content {
      name     = rule.key
      priority = rule.value
      override_action {
        dynamic "count" {
          for_each = var.waf_block ? [] : [1]
          content {}
        }
        dynamic "none" {
          for_each = var.waf_block ? [1] : []
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.key
          # Console edits post JSON bodies over 8 KB; never block on size alone.
          dynamic "rule_action_override" {
            for_each = rule.key == "AWSManagedRulesCommonRuleSet" ? ["SizeRestrictions_BODY"] : []
            content {
              name = rule_action_override.value
              action_to_use {
                count {}
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = true
      }
    }
  }

  # Per client IP over 5 minutes.
  rule {
    name     = "RatePerIp"
    priority = 40
    action {
      dynamic "count" {
        for_each = local.rate_action == "count" ? [1] : []
        content {}
      }
      dynamic "block" {
        for_each = local.rate_action == "block" ? [1] : []
        content {}
      }
    }
    statement {
      rate_based_statement {
        limit              = 2000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "RatePerIp"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "platform-cloudfront"
    sampled_requests_enabled   = true
  }
}

resource "aws_ssm_parameter" "waf" {
  for_each = {
    cloudfront-web-acl-arn = aws_wafv2_web_acl.cloudfront.arn
  }
  name  = "/platform/waf/${each.key}"
  type  = "String"
  value = each.value
}

output "platform" {
  value = {
    postgres_endpoint  = aws_db_instance.platform.address
    postgres_resource  = aws_db_instance.platform.resource_id
    cloudfront_acl_arn = aws_wafv2_web_acl.cloudfront.arn
    waf_mode           = var.waf_block ? "block" : "count"
  }
}

# Two web ACLs shared by every product in prod. Products attach them from their own SST stacks
# using the ARNs published in SSM (Mumbai):
#   /platform/waf/cloudfront-web-acl-arn  -> CloudFront distributions (webAclId)
#   /platform/waf/cognito-web-acl-arn     -> aws.wafv2.WebAclAssociation on each user pool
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
  name        = "prod-cloudfront"
  description = "Shared edge ACL for every product's CloudFront distributions"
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
          # Admin product edits and imports post JSON bodies over 8 KB; never block on size alone.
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

  # Per client IP over 5 minutes. Generous: shoppers behind one carrier NAT share an IP.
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
    metric_name                = "prod-cloudfront"
    sampled_requests_enabled   = true
  }
}

# Cognito's own endpoints (sign-in, sign-up, reset codes) are called straight from browsers and
# apps, not through CloudFront, so they need a regional ACL in Mumbai.
resource "aws_wafv2_web_acl" "cognito" {
  name        = "prod-cognito"
  description = "Shared ACL for every product's Cognito user pools"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 10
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
        name        = "AWSManagedRulesAmazonIpReputationList"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "CognitoIpReputation"
      sampled_requests_enabled   = true
    }
  }

  # Auth calls per IP over 5 minutes: slows password spraying and reset-code abuse.
  rule {
    name     = "AuthRatePerIp"
    priority = 20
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
        limit              = 300
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "CognitoAuthRatePerIp"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "prod-cognito"
    sampled_requests_enabled   = true
  }
}

resource "aws_ssm_parameter" "waf" {
  for_each = {
    cloudfront-web-acl-arn = aws_wafv2_web_acl.cloudfront.arn
    cognito-web-acl-arn    = aws_wafv2_web_acl.cognito.arn
  }
  name  = "/platform/waf/${each.key}"
  type  = "String"
  value = each.value
}

output "prod" {
  value = {
    postgres_endpoint  = aws_db_instance.prod.address
    postgres_resource  = aws_db_instance.prod.resource_id
    cloudfront_acl_arn = aws_wafv2_web_acl.cloudfront.arn
    cognito_acl_arn    = aws_wafv2_web_acl.cognito.arn
    waf_mode           = var.waf_block ? "block" : "count"
  }
}

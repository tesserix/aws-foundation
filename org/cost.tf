# Money alarms. The management account's budget and monitor cover the whole org.

resource "aws_budgets_budget" "monthly" {
  name         = "org-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.billing_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.billing_alert_email]
  }
}

# Catches the forgotten NAT Gateway or runaway Lambda within a day, not at month end.
# AWS creates these two at signup and allows only one per-service monitor, so adopt them.
import {
  to = aws_ce_anomaly_monitor.services
  id = "arn:aws:ce::329930151578:anomalymonitor/681ce000-b676-4d4b-95b3-7c2ce440d31d"
}

import {
  to = aws_ce_anomaly_subscription.daily
  id = "arn:aws:ce::329930151578:anomalysubscription/e4b6150e-bd0c-4e0d-9405-494d509fd862"
}

resource "aws_ce_anomaly_monitor" "services" {
  name              = "Default-Services-Monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "daily" {
  name             = "Default-Services-Subscription"
  frequency        = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.services.arn]

  subscriber {
    type    = "EMAIL"
    address = var.billing_alert_email
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.anomaly_alert_usd)]
    }
  }
}

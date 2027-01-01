mock_provider "aws" {
  mock_resource "aws_organizations_organization" {
    defaults = { roots = [{ id = "r-synthetic", arn = "arn:aws:organizations::329930151578:root/o-synthetic/r-synthetic", name = "Root", policy_types = [] }] }
  }
}

override_resource {
  target = aws_organizations_organization.this
  values = { roots = [{ id = "r-synthetic", arn = "arn:aws:organizations::329930151578:root/o-synthetic/r-synthetic", name = "Root", policy_types = [] }] }
}
override_resource {
  target = aws_organizations_policy.region_restriction
  values = {}
}
override_resource {
  target = aws_ce_anomaly_monitor.services
  values = { arn = "arn:aws:ce::329930151578:anomalymonitor/681ce000-b676-4d4b-95b3-7c2ce440d31d" }
}
override_resource {
  target = aws_ce_anomaly_subscription.daily
  values = {}
}

variables {
  organization_id     = "o-synthetic"
  region_policy_id    = "p-synthetic"
  billing_alert_email = "synthetic@example.test"
  accounts = {
    clients = { email = "aws-clients@tesserix.app" }
  }
}

run "clients_account_is_never_closed_on_removal" {
  command = plan
  assert {
    condition     = aws_organizations_account.member["clients"].close_on_deletion == false
    error_message = "Removing the clients account from config must never close it."
  }
  assert {
    condition     = aws_organizations_account.member["clients"].email == "aws-clients@tesserix.app"
    error_message = "The clients account uses its own mailbox."
  }
}

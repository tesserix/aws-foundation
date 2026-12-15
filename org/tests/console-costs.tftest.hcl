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
  accounts            = {}
  billing_alert_email = "synthetic@example.test"
}

run "console_cost_reader_is_read_only_and_trusts_only_the_console_server" {
  command = plan
  assert {
    condition     = aws_iam_role.console_cost_reader.name == "tesserix-console-cost-reader"
    error_message = "The console's COST_READER_ROLE_ARN names this role."
  }
  assert {
    condition     = jsondecode(aws_iam_role.console_cost_reader.assume_role_policy).Statement[0].Principal.AWS == "arn:aws:iam::916521377677:root" && jsondecode(aws_iam_role.console_cost_reader.assume_role_policy).Statement[0].Condition.ArnLike["aws:PrincipalArn"] == "arn:aws:iam::916521377677:role/tesserix-platform-production-ConsoleServerApsouth1Role-*"
    error_message = "Only the console server role in the platform account may assume the cost reader."
  }
  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.console_cost_reader.policy).Statement[0].Action) == toset(["ce:GetCostAndUsage", "ce:GetCostForecast", "organizations:ListAccounts"]) && length(jsondecode(aws_iam_role_policy.console_cost_reader.policy).Statement) == 1
    error_message = "The cost reader reads costs and account names, nothing else."
  }
}

run "sst_tags_are_active_for_cost_allocation" {
  command = plan
  assert {
    condition     = toset(keys(aws_ce_cost_allocation_tag.sst)) == toset(["sst:app", "sst:stage"]) && alltrue([for t in aws_ce_cost_allocation_tag.sst : t.status == "Active"])
    error_message = "The console splits costs by sst:app; both SST tags must be active."
  }
}

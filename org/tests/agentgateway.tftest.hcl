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

run "default_does_not_open_sydney" {
  command = plan
  assert {
    condition     = length(aws_organizations_policy.agentgateway_sydney) == 0 && jsondecode(aws_organizations_policy.region_restriction.content) == jsondecode(file("policies/region-restriction.json"))
    error_message = "The review flag must preserve the existing organization restriction by default."
  }
}

run "sydney_exception_is_exact_roles_and_service_scoped" {
  command = plan
  variables { enable_agentgateway_sydney = true }
  assert {
    condition     = length(jsondecode(aws_organizations_policy.agentgateway_sydney[0].content).Statement[1].Condition.ArnNotEquals["aws:PrincipalArn"]) == 4 && alltrue([for arn in jsondecode(aws_organizations_policy.agentgateway_sydney[0].content).Statement[1].Condition.ArnNotEquals["aws:PrincipalArn"] : startswith(arn, "arn:aws:iam::838547582458:role/agentgateway-production-") && !strcontains(arn, "*")])
    error_message = "Never exempt all accounts, SSO administrators or wildcard role names."
  }
  assert {
    condition     = length(aws_organizations_policy.agentgateway_sydney[0].content) <= 5120 && length(aws_organizations_policy.region_restriction.content) <= 5120 && length(jsondecode(aws_organizations_policy.region_restriction.content).Statement) == 2
    error_message = "Split policy must preserve the existing east/west constraints and meet SCP size limits."
  }
  assert {
    condition     = !contains(jsondecode(aws_organizations_policy.agentgateway_sydney[0].content).Statement[2].NotAction, "ec2:RunInstances") && !contains(jsondecode(aws_organizations_policy.agentgateway_sydney[0].content).Statement[2].NotAction, "*")
    error_message = "The exception must not permit unrelated Sydney compute or every service."
  }
}

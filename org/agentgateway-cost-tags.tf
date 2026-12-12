variable "activate_agentgateway_cost_tags" {
  description = "Activate these user-defined billing tags after tagged resources appear in Billing. Requires the management-account billing owner."
  type        = bool
  default     = false
}

resource "aws_ce_cost_allocation_tag" "agentgateway" {
  for_each = var.activate_agentgateway_cost_tags ? toset(["service", "environment", "cost-centre", "owner"]) : toset([])
  tag_key  = each.value
  status   = "Active"
}

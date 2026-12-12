variable "deployment_auth_mode" {
  description = "foundation: management -> existing member role -> gateway role. member: existing production member role -> gateway role. direct: already assumed gateway/OIDC role. Backend credentials stay with the source session."
  type        = string
  default     = "foundation"
  validation {
    condition     = contains(["foundation", "member", "direct"], var.deployment_auth_mode)
    error_message = "Choose foundation, member or direct authentication explicitly."
  }
}

locals {
  deployment_role_chain = concat(
    var.deployment_auth_mode == "foundation" ? ["arn:aws:iam::838547582458:role/OrganizationAccountAccessRole"] : [],
    var.deployment_auth_mode == "direct" ? [] : ["arn:aws:iam::838547582458:role/agentgateway-production-deploy"]
  )
}

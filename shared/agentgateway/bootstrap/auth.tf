variable "deployment_auth_mode" {
  description = "foundation: management source session. member: already assumed existing production OrganizationAccountAccessRole."
  type        = string
  default     = "foundation"
  validation {
    condition     = contains(["foundation", "member"], var.deployment_auth_mode)
    error_message = "Bootstrap requires the existing foundation/member operator path, not the restricted gateway deploy role."
  }
}

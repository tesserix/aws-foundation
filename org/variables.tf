variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "organization_id" {
  description = "o-xxxxxxxxxx (Organizations console)"
  type        = string
}

variable "region_policy_id" {
  description = "Id of the AdvancedModeRegionRestrictionSecurityControlPolicy SCP that AWS created"
  type        = string
}

# One entry per member account. Each needs an email no other AWS account uses.
# Adding an account is one line.
variable "accounts" {
  type = map(object({ email = string }))
}

variable "billing_alert_email" {
  type = string
}

variable "monthly_budget_usd" {
  type    = number
  default = 250
}

variable "anomaly_alert_usd" {
  description = "Email when a single day's unexpected spend exceeds this"
  type        = number
  default     = 10
}

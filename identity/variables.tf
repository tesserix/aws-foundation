# People invited from the Identity Center console, keyed by a short name. Emails stay in the
# gitignored terraform.tfvars. Keys must not be "ops". Add someone only after they are invited.
variable "people" {
  type = map(object({
    email = string
  }))
}

# Keys from var.people who also get Admin on the management and prod accounts, on top of the
# default grant. Keep this short: management Admin can change org policy, billing and Identity Center.
variable "admin_people" {
  type    = set(string)
  default = []
  validation {
    condition     = alltrue([for k in var.admin_people : contains(keys(var.people), k)])
    error_message = "Every admin_people key must also be a key in people."
  }
}

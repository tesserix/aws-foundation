# People invited from the Identity Center console, keyed by a short name. Emails stay in the
# gitignored terraform.tfvars. Keys must not be "ops". Add someone only after they are invited.
variable "people" {
  type = map(object({
    email = string
  }))
}

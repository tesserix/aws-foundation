# Copy to terraform.tfvars (gitignored) and fill in real values.
organization_id  = "o-xxxxxxxxxx"
region_policy_id = "p-xxxxxxxx"

accounts = {
  platform    = { email = "aws-platform@tesserix.app" } # shared CMS, shared services
  prod        = { email = "aws-prod@tesserix.app" }
  development = { email = "aws-development@tesserix.app" }
  clients     = { email = "aws-clients@tesserix.app" } # apps Tesserix hosts for clients
}

billing_alert_email = "aws-billing@tesserix.app"
monthly_budget_usd  = 250
anomaly_alert_usd   = 10

variable "enable_metered_monitoring" {
  type        = bool
  default     = false
  description = "Opt in only after the owner approves usage-based GuardDuty and automatic notification costs."
}

module "free_controls" {
  source = "../free-account-security"
}

moved {
  from = aws_s3_account_public_access_block.this
  to   = module.free_controls.aws_s3_account_public_access_block.this
}
moved {
  from = aws_accessanalyzer_analyzer.this
  to   = module.free_controls.aws_accessanalyzer_analyzer.this
}

resource "aws_guardduty_detector" "this" {
  enable                       = var.enable_metered_monitoring
  finding_publishing_frequency = "FIFTEEN_MINUTES"

  lifecycle { prevent_destroy = true }
}

resource "aws_guardduty_detector_feature" "optional" {
  for_each = toset([
    "S3_DATA_EVENTS", "EKS_AUDIT_LOGS", "EKS_RUNTIME_MONITORING", "RUNTIME_MONITORING",
    "EBS_MALWARE_PROTECTION", "RDS_LOGIN_EVENTS", "LAMBDA_NETWORK_LOGS",
  ])
  detector_id = aws_guardduty_detector.this.id
  name        = each.value
  status      = "DISABLED"
}

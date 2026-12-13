variable "enable_metered_monitoring" {
  type        = bool
  default     = false
  description = "Opt in only after the owner approves usage-based GuardDuty and automatic notification costs."
}

resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true

  lifecycle { prevent_destroy = true }
}

resource "aws_guardduty_detector" "this" {
  enable                       = var.enable_metered_monitoring
  finding_publishing_frequency = "FIFTEEN_MINUTES"

  lifecycle { prevent_destroy = true }
}

resource "aws_accessanalyzer_analyzer" "this" {
  analyzer_name = "account-external-access"
  type          = "ACCOUNT"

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

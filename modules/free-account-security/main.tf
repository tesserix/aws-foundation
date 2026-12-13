resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true

  lifecycle { prevent_destroy = true }
}

resource "aws_accessanalyzer_analyzer" "this" {
  analyzer_name = "account-external-access"
  type          = "ACCOUNT"

  lifecycle { prevent_destroy = true }
}


output "public_access_block_enforced" {
  value = aws_s3_account_public_access_block.this.block_public_acls && aws_s3_account_public_access_block.this.ignore_public_acls && aws_s3_account_public_access_block.this.block_public_policy && aws_s3_account_public_access_block.this.restrict_public_buckets
}
output "analyzer_type" { value = aws_accessanalyzer_analyzer.this.type }

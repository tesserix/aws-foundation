mock_provider "aws" {}

run "every_account_blocks_public_storage_and_keeps_external_access_analysis" {
  command = plan
  assert {
    condition     = aws_s3_account_public_access_block.this.block_public_acls && aws_s3_account_public_access_block.this.ignore_public_acls && aws_s3_account_public_access_block.this.block_public_policy && aws_s3_account_public_access_block.this.restrict_public_buckets
    error_message = "All four account-level S3 public access protections must be active."
  }
  assert {
    condition     = aws_accessanalyzer_analyzer.this.type == "ACCOUNT"
    error_message = "Use the standard external analyzer; do not enable paid unused/internal access analysis."
  }
}

locals {
  inventory_bucket = "tesserix-solo-catalog-916521377677"
  inventory_arn    = "arn:aws:s3:::${local.inventory_bucket}"
}

resource "aws_s3_bucket" "inventory" {
  bucket = local.inventory_bucket
  lifecycle { prevent_destroy = true }
}

resource "aws_s3_bucket_public_access_block" "inventory" {
  bucket                  = aws_s3_bucket.inventory.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "inventory" {
  bucket = aws_s3_bucket.inventory.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_iam_role_policy" "inventory" {
  name       = "solo-catalog-sync"
  role       = aws_iam_role.task.name
  depends_on = [aws_s3_bucket_versioning.inventory, aws_s3_bucket_public_access_block.inventory]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = ["bedrock:ListFoundationModels", "bedrock:ListInferenceProfiles"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-south-1" } }
      },
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.inventory_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = [for cloud in ["bedrock", "vertex"] : "${local.inventory_arn}/inventory/v1/${cloud}.json"]
      }
    ]
  })
}

# Create before publishing the ARM64 adapter. The service accepts a digest only.
resource "aws_ecr_repository" "gateway" {
  name                 = "agentgateway-adapter"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  image_scanning_configuration {
    scan_on_push = true
  }
  lifecycle { prevent_destroy = true }
}

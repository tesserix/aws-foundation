resource "aws_ecr_repository" "registry" {
  name                 = "agentic-registry"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  image_scanning_configuration {
    scan_on_push = true
  }
  lifecycle { prevent_destroy = true }
}

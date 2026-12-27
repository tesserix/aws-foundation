# The app release role already exists. Manage only the diagnostic grant.
resource "aws_iam_role_policy" "fe3dr_push_smoke" {
  name   = "Fe3drPushSmoke"
  role   = "fe3dr-vendor-release-ci"
  policy = file("${path.module}/fe3dr-push.json")
}

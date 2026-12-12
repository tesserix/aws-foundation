mock_provider "google" {}

run "federation_is_exact_aws_role_and_predict_only" {
  command = plan
  assert {
    condition     = google_iam_workload_identity_pool_provider.aws.aws[0].account_id == "838547582458" && strcontains(google_iam_workload_identity_pool_provider.aws.attribute_condition, "assumed-role/agentgateway-production-vertex/") && strcontains(google_iam_workload_identity_pool_provider.aws.attribute_condition, "assertion.account == '838547582458'")
    error_message = "Never trust all AWS accounts, development roles or every principal in a pool."
  }
  assert {
    condition     = google_project_iam_custom_role.vertex.permissions == toset(["aiplatform.endpoints.predict"]) && google_service_account_iam_member.federation.role == "roles/iam.workloadIdentityUser" && alltrue([for api in google_project_service.api : !api.disable_on_destroy])
    error_message = "Vertex authority must be invocation-only and teardown must not disable shared APIs."
  }
}

run "reject_foreign_gcp_project" {
  command = plan
  variables { project_id = "foreign-project" }
  expect_failures = [var.project_id]
}

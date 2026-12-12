# Template only. Replace client/model entries with verified production metadata.
# No secret values belong in this file or Terraform state.
deployment_auth_mode = "foundation" # management login; provider chains through the existing production member role
clients = {
  production-example  = { client_id = "REPLACE_PRODUCTION_CLIENT", account_id = "838547582458", environment = "production", requests_per_min = 120, tokens_per_min = 100000 }
  platform-example    = { client_id = "REPLACE_PLATFORM_CLIENT", account_id = "916521377677", environment = "platform", requests_per_min = 60, tokens_per_min = 30000 }
  development-example = { client_id = "REPLACE_DEVELOPMENT_CLIENT", account_id = "737498657979", environment = "development", requests_per_min = 10, tokens_per_min = 5000 }
}

bedrock_models = {
  "REPLACE_APPROVED_SYDNEY_MODEL_ID" = ["arn:aws:bedrock-mantle:ap-southeast-2::model/REPLACE_APPROVED_SYDNEY_MODEL_ID"]
}

# Populate from gcp/'s vertex_contract output; do not invent the project number.
vertex = {
  project_id      = "tesseracthub-480811"
  wif_audience    = "//iam.googleapis.com/projects/849928263410/locations/global/workloadIdentityPools/agentgateway-production/providers/aws-production"
  service_account = "agentgateway-production@tesseracthub-480811.iam.gserviceaccount.com"
  models          = ["google/gemini-2.5-flash"] # Verify regional availability first.
}

require_vertex        = true
max_output_tokens     = 4096
guardrail_threshold   = 0.5
log_retention_days    = 14
enable_model_fallback = false
model_aliases         = {}
enable_domain         = false
certificate_arn       = null # dns/'s validated certificate output
web_acl_arn           = null # consume foundation's existing production SSM contract automatically

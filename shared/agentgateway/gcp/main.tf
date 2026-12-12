terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers {
    google = { source = "hashicorp/google", version = "= 8.12.0" }
  }
  backend "s3" {
    expected_bucket_owner = "329930151578"
    allowed_account_ids   = ["329930151578", "838547582458"]
    key                   = "shared/agentgateway/gcp.tfstate"
    region                = "ap-south-1"
    use_lockfile          = true
    encrypt               = true
  }
}

variable "project_id" {
  type    = string
  default = "tesseracthub-480811"
  validation {
    condition     = var.project_id == "tesseracthub-480811"
    error_message = "This production stack must not mutate another GCP project."
  }
}

provider "google" {
  project = var.project_id
  region  = "australia-southeast1"
  default_labels = {
    product    = "shared"
    managed_by = "terraform", repository = "aws-foundation", service = "agentgateway", environment = "production"
    owner      = "platform", cost_centre = "shared-ai", data_classification = "restricted", criticality = "tier-1"
  }
}

data "google_project" "production" { project_id = var.project_id }

resource "google_project_service" "api" {
  for_each           = toset(["aiplatform.googleapis.com", "iamcredentials.googleapis.com", "sts.googleapis.com"])
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_service_account" "vertex" {
  project      = var.project_id
  account_id   = "agentgateway-production"
  display_name = "Shared AWS production gateway Vertex invoker"
  description  = "owner=platform; cost-centre=shared-ai; environment=production; repository=tesserix/aws-foundation; keyless AWS federation only"
  lifecycle { prevent_destroy = true }
}

resource "google_project_iam_custom_role" "vertex" {
  project     = var.project_id
  role_id     = "agentgatewayVertexInvoker"
  title       = "Production gateway model inference"
  description = "owner=platform; cost-centre=shared-ai; predict only; models constrained by the gateway"
  permissions = ["aiplatform.endpoints.predict"]
}

resource "google_project_iam_member" "vertex" {
  project = var.project_id
  role    = google_project_iam_custom_role.vertex.name
  member  = "serviceAccount:${google_service_account.vertex.email}"
}

resource "google_iam_workload_identity_pool" "aws" {
  project                   = var.project_id
  workload_identity_pool_id = "agentgateway-production"
  display_name              = "Production AWS gateway"
  description               = "owner=platform; cost-centre=shared-ai; exact production Vertex role only; no development principals"
  lifecycle { prevent_destroy = true }
}

resource "google_iam_workload_identity_pool_provider" "aws" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.aws.workload_identity_pool_id
  workload_identity_pool_provider_id = "aws-production"
  attribute_mapping = {
    "google.subject"        = "assertion.arn"
    "attribute.aws_account" = "assertion.account"
    "attribute.aws_role"    = "assertion.arn.extract('assumed-role/{role_name}/')"
  }
  attribute_condition = "assertion.account == '838547582458' && assertion.arn.startsWith('arn:aws:sts::838547582458:assumed-role/agentgateway-production-vertex/')"
  aws { account_id = "838547582458" }
  depends_on = [google_project_service.api]
}

resource "google_service_account_iam_member" "federation" {
  service_account_id = google_service_account.vertex.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.aws.name}/attribute.aws_role/agentgateway-production-vertex"
}

output "vertex_contract" {
  value = {
    project_id      = var.project_id
    project_number  = data.google_project.production.number
    wif_audience    = "//iam.googleapis.com/${google_iam_workload_identity_pool_provider.aws.name}"
    service_account = google_service_account.vertex.email
    location        = "australia-southeast1"
  }
}

variable "clients" {
  description = "Existing approved Zitadel machine clients. IDs are metadata; credential values never enter Terraform. Provision identities in the identity owner first."
  type = map(object({
    client_id        = string
    account_id       = string
    environment      = string
    requests_per_min = number
    tokens_per_min   = number
  }))
  validation {
    condition = length(var.clients) > 0 && length(distinct([for c in var.clients : c.client_id])) == length(var.clients) && alltrue([
      for c in var.clients : (
        can(regex("^[^[:space:]*]+$", c.client_id)) &&
        lookup({
          development = "737498657979"
          platform    = "916521377677"
          production  = "838547582458"
        }, c.environment, "") == c.account_id && c.account_id != "" &&
        c.requests_per_min > 0 && floor(c.requests_per_min) == c.requests_per_min &&
        c.tokens_per_min > 0 && floor(c.tokens_per_min) == c.tokens_per_min
      )
    ])
    error_message = "Use distinct, explicit machine client IDs, the matching environment account and positive whole-number RPM and TPM quotas."
  }
}

variable "bedrock_models" {
  description = "Approved exact model IDs and all IAM resources required by their inference profiles. Verify Sydney availability and destination regions before use."
  type        = map(set(string))
  validation {
    condition = length(var.bedrock_models) > 0 && alltrue([
      for name, arns in var.bedrock_models : !strcontains(name, "*") && length(arns) > 0 && alltrue([
        for arn in arns : can(regex("^arn:aws:(bedrock|bedrock-mantle):ap-southeast-2:([0-9]{12})?:(foundation-model|inference-profile|application-inference-profile|model)/[^*]+$", arn))
      ])
    ])
    error_message = "Use exact model/profile resources in Sydney only; cross-region/global inference is not implicitly authorized."
  }
}

variable "vertex" {
  description = "Output contract from gcp/. A missing value deliberately prevents a Vertex target from being provisioned."
  type = object({
    project_id      = string
    wif_audience    = string
    service_account = string
    models          = set(string)
  })
  default = null
  validation {
    condition = var.vertex == null ? true : (
      can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.vertex.project_id)) &&
      can(regex("^//iam.googleapis.com/projects/[0-9]+/locations/global/workloadIdentityPools/agentgateway-production/providers/aws-production$", var.vertex.wif_audience)) &&
      endswith(var.vertex.service_account, "@${var.vertex.project_id}.iam.gserviceaccount.com") &&
      length(var.vertex.models) > 0 && alltrue([for m in var.vertex.models : can(regex("^google/[a-zA-Z0-9._-]+$", m))])
    )
    error_message = "Vertex requires the dedicated production federation contract and exact approved Google model IDs."
  }
}

variable "require_vertex" {
  description = "Production defaults to both providers. Set false only for an explicitly reviewed Bedrock-only bootstrap phase."
  type        = bool
  default     = true
}

variable "max_output_tokens" {
  type    = number
  default = 4096
  validation {
    condition     = var.max_output_tokens >= 1 && var.max_output_tokens <= 8192 && floor(var.max_output_tokens) == var.max_output_tokens
    error_message = "Choose an integer output bound from 1 to 8192."
  }
}

variable "guardrail_threshold" {
  type    = number
  default = 0.5
  validation {
    condition     = var.guardrail_threshold > 0 && var.guardrail_threshold < 1
    error_message = "Guardrail confidence must be strictly between zero and one."
  }
}

variable "enable_domain" {
  description = "Attach the verified ACM certificate and domain to CloudFront. Does not modify Cloudflare DNS; cutover is a separate approved operation."
  type        = bool
  default     = false
}

variable "certificate_arn" {
  description = "Existing validated ACM certificate in us-east-1 covering agentgateway.tesserix.app; managed in the DNS/certificate owner."
  type        = string
  default     = null
  validation {
    condition     = var.certificate_arn == null ? true : can(regex("^arn:aws:acm:us-east-1:838547582458:certificate/[a-z0-9-]+$", var.certificate_arn))
    error_message = "CloudFront requires a production-account us-east-1 ACM certificate."
  }
}

variable "web_acl_arn" {
  description = "Optional CloudFront WAF override; default reuses foundation's /platform/waf/cloudfront-web-acl-arn metadata in Mumbai."
  type        = string
  default     = null
  validation {
    condition     = var.web_acl_arn == null ? true : can(regex("^arn:aws:wafv2:us-east-1:838547582458:global/webacl/[^/]+/[a-z0-9-]+$", var.web_acl_arn))
    error_message = "Use a production CloudFront WAF ARN, not a regional ACL."
  }
}

variable "log_retention_days" {
  type    = number
  default = 14
  validation {
    condition     = contains([7, 14, 30], var.log_retention_days)
    error_message = "Use bounded diagnostic retention of 7, 14 or 30 days."
  }
}

variable "workload_boundary_arn" {
  description = "Permissions boundary created by bootstrap/. Deployment may pass roles only with this boundary."
  type        = string
  default     = "arn:aws:iam::838547582458:policy/agentgateway-production-workloads"
}

variable "model_aliases" {
  description = "Optional stable chat aliases mapping compatible approved Vertex and Bedrock models. No embedding or tool-effect replay aliases."
  type        = map(object({ vertex_model = string, bedrock_model = string, priority = number }))
  default     = {}
  validation {
    condition = length(var.model_aliases) <= 10 && length(distinct([for m in values(var.model_aliases) : m.priority])) == length(var.model_aliases) && alltrue([for alias, m in var.model_aliases :
      can(regex("^chat-[a-z0-9-]+$", alias)) && m.priority >= 1 && m.priority <= 1000000 && floor(m.priority) == m.priority && contains(keys(var.bedrock_models), m.bedrock_model) && (var.vertex == null ? false : contains(var.vertex.models, m.vertex_model))
    ])
    error_message = "At most ten aliases may reference approved models, with distinct stable integer priorities from 1 to 1000000."
  }
}

variable "enable_model_fallback" {
  description = "Enable only after synthetic parity, denial and unknown-outcome checks. Fallback before first byte on availability/quota failures only."
  type        = bool
  default     = false
}

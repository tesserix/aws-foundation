variable "clients" {
  description = "One approved machine identity per consumer and environment."
  type        = map(string)
  validation {
    condition = length(var.clients) > 0 && length(distinct(values(var.clients))) == length(var.clients) && alltrue([
      for client in values(var.clients) : can(regex("^[a-z0-9]{25,26}$", client))
    ])
    error_message = "Use unique Cognito machine client IDs. Do not share identities across environments."
  }
}
variable "bedrock_model" {
  type = string
  validation {
    condition     = contains(["openai.gpt-oss-20b-1:0", "openai.gpt-oss-120b-1:0"], var.bedrock_model)
    error_message = "Select an approved Mumbai on-demand foundation model, never an inference profile."
  }
}
variable "vertex_model" {
  type = string
  validation {
    condition     = contains(["google/gemini-3.5-flash-lite", "google/gemini-3.5-flash"], var.vertex_model)
    error_message = "Use an approved Gemini model available in asia-south1."
  }
}
variable "adapter_image" {
  type = string
  validation {
    condition     = can(regex("^916521377677[.]dkr[.]ecr[.]ap-south-1[.]amazonaws[.]com/agentgateway-adapter@sha256:[0-9a-f]{64}$", var.adapter_image))
    error_message = "Use the immutable Mumbai platform adapter digest."
  }
}
variable "certificate_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:acm:ap-south-1:916521377677:certificate/[a-f0-9-]{36}$", var.certificate_arn))
    error_message = "Use an issued Mumbai platform certificate covering agentgateway.tesserix.app."
  }
}
variable "public_subnets" { type = set(string) }
variable "ingress_cidrs" {
  description = "Static egress addresses for approved pre-cutover probes only."
  type        = set(string)
  validation {
    condition     = length(var.ingress_cidrs) > 0 && alltrue([for c in var.ingress_cidrs : can(cidrnetmask(c)) && endswith(c, "/32")])
    error_message = "Restrict pre-cutover access to specific IPv4 addresses."
  }
}

variable "browser_client_id" {
  type        = string
  description = "Google-only browser app client from the Platform identity stack."
  validation {
    condition     = can(regex("^[a-z0-9]{25,26}$", var.browser_client_id)) && !contains(values(var.clients), var.browser_client_id)
    error_message = "Browser and machine app clients must be separate."
  }
}

variable "console_database" {
  description = "Isolated Platform PostgreSQL connection for the native hybrid configuration store."
  type = object({
    secret_arn    = string
    client_sg     = string
    models_seeded = optional(bool, false)
  })
  default = null
  validation {
    condition = var.console_database == null ? true : (
      can(regex("^arn:aws:secretsmanager:ap-south-1:916521377677:secret:platform/agentgateway-db-[A-Za-z0-9]{6}$", var.console_database.secret_arn)) &&
      can(regex("^sg-[a-f0-9]{17}$", var.console_database.client_sg))
    )
    error_message = "Use the dedicated Mumbai gateway database secret and client group."
  }
}

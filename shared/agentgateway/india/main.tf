terraform {
  required_version = ">= 1.15, < 2.0"
  required_providers { aws = { source = "hashicorp/aws", version = "= 6.75.0" } }
  backend "s3" {
    bucket              = "tesserix-agent-state-916521377677"
    key                 = "shared/agentgateway/india-invoke.tfstate"
    region              = "ap-south-1"
    allowed_account_ids = ["916521377677"]
    use_lockfile        = true
    encrypt             = true
  }
}
provider "aws" {
  region              = "ap-south-1"
  allowed_account_ids = ["916521377677"]
}

# Snapshot from Mumbai on 2026-12-25. Excludes the eight existing direct grants.
# No Marketplace subscriptions, automatic catalog expansion or agent permissions.
locals {
  direct = [
    "amazon.titan-embed-image-v1",
    "amazon.titan-embed-text-v2:0",
    "cohere.embed-english-v3",
    "cohere.embed-multilingual-v3",
    "deepseek.v3-v1:0",
    "deepseek.v3.2",
    "google.gemma-3-12b-it",
    "google.gemma-3-27b-it",
    "minimax.minimax-m2",
    "minimax.minimax-m2.1",
    "minimax.minimax-m2.5",
    "mistral.devstral-2-123b",
    "mistral.magistral-small-2509",
    "mistral.ministral-3-8b-instruct",
    "mistral.mistral-large-2402-v1:0",
    "mistral.mistral-large-3-675b-instruct",
    "mistral.voxtral-mini-3b-2507",
    "mistral.voxtral-small-24b-2507",
    "moonshot.kimi-k2-thinking",
    "nvidia.nemotron-nano-12b-v2",
    "nvidia.nemotron-nano-3-30b",
    "nvidia.nemotron-nano-9b-v2",
    "nvidia.nemotron-super-3-120b",
    "openai.gpt-oss-safeguard-120b",
    "openai.gpt-oss-safeguard-20b",
    "qwen.qwen3-coder-30b-a3b-v1:0",
    "qwen.qwen3-coder-480b-a35b-v1:0",
    "qwen.qwen3-next-80b-a3b",
    "qwen.qwen3-vl-235b-a22b",
    "zai.glm-4.7",
    "zai.glm-4.7-flash",
    "zai.glm-5",
  ]
  profiles = [
    "anthropic.claude-haiku-4-5-20251001-v1:0",
    "anthropic.claude-haiku-5-5",
    "anthropic.claude-opus-5",
    "anthropic.claude-sonnet-5",
    "anthropic.claude-sonnet-5-6",
    "moonshotai.kimi-k3",
    "moonshotai.kimi-k3.1",
    "openai.gpt-5.6-luna",
    "openai.gpt-5.6-terra",
  ]
  profile_arns = [for m in local.profiles : "arn:aws:bedrock:ap-south-1:916521377677:inference-profile/in.${m}"]
  invoke       = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
}

resource "aws_iam_role_policy" "india" {
  name = "gateway-india-invoke"
  role = "agentgateway-platform-vertex"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = local.invoke
        Resource  = concat(local.profile_arns, [for m in local.direct : "arn:aws:bedrock:ap-south-1::foundation-model/${m}"])
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-south-1" } }
      },
      {
        Effect = "Allow"
        Action = local.invoke
        Resource = flatten([for m in local.profiles : [
          for region in ["ap-south-1", "ap-south-2"] : "arn:aws:bedrock:${region}::foundation-model/${m}"
        ]])
        Condition = { StringEquals = {
          "aws:RequestedRegion"         = "ap-south-1"
          "bedrock:InferenceProfileArn" = local.profile_arns
        } }
      }
    ]
  })
}

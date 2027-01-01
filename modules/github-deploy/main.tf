# GitHub Actions -> AWS without stored keys. One OIDC provider and one deploy role per account.
#
# Trust is pinned to GitHub *environments*, not branches: a workflow job must declare
# `environment: <name>` to get credentials, and the production environment carries the
# required-reviewer gate in GitHub. Forked PRs cannot reach these environments.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "github_org" {
  type = string
}

variable "repos" {
  description = "Repo names (without org) allowed to deploy into this account"
  type        = list(string)
}

variable "environments" {
  description = "GitHub environment names whose jobs may assume the role"
  type        = list(string)
}

variable "repository_subject_prefixes" {
  description = "Exact immutable GitHub OIDC prefixes for repositories using ID-based subjects"
  type        = map(string)
  default     = {}
  validation {
    condition = alltrue([
      for repo, prefix in var.repository_subject_prefixes :
      contains(var.repos, repo) && can(regex("^repo:[A-Za-z0-9_.-]+@[0-9]+/[A-Za-z0-9_.-]+@[0-9]+$", prefix))
    ])
    error_message = "Overrides must name an allowed repository and an exact immutable subject prefix."
  }
}

locals {
  subjects = flatten([
    for r in var.repos : [
      for e in var.environments : "${lookup(var.repository_subject_prefixes, r, "repo:${var.github_org}/${r}")}:environment:${e}"
    ]
  ])
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # No thumbprint: AWS validates GitHub's certificate against its own trusted CAs.
}

resource "aws_iam_role" "deploy" {
  name                 = "github-deploy"
  max_session_duration = 7200 # SST deploys with CloudFront can outlast the 1h default

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = local.subjects
        }
      }
    }]
  })
}

# shortcut: admin (approved by the user 2026-12-05), because SST creates IAM roles, Lambdas,
# CloudFront etc. and its exact permission set shifts between versions. The guard is the trust
# policy above plus the org SCPs. Tighten to a scoped policy once the first app's deploys are stable.
resource "aws_iam_role_policy_attachment" "deploy_admin" {
  role       = aws_iam_role.deploy.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

output "role_arn" {
  value = aws_iam_role.deploy.arn
}

output "subjects" {
  description = "GitHub OIDC subjects the deploy role trusts"
  value       = local.subjects
}

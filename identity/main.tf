# Who can sign in to which account, through IAM Identity Center (us-east-1).
# Applied from the management account, which owns the Identity Center instance.
# Permission sets were switched on by hand on 2026-12-05 (`update-instance
# --permission-sets-enabled`, can't be undone); this stack starts from there.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.28" }
  }
  backend "s3" {
    # terraform init -backend-config="bucket=<state_bucket>"
    key          = "identity/terraform.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
  }
}

# Identity Center lives in us-east-1, not the workload region.
provider "aws" {
  region = "us-east-1"
  default_tags { tags = { managed-by = "terraform", stack = "identity" } }
}

locals {
  instance_arn      = "arn:aws:sso:::instance/ssoins-7223cda4dc3f6833"
  identity_store_id = "64b8e4a8-c061-702b-25fa-e96850e98408"
  # Account ids come from `terraform output` in ../org.
  accounts = {
    management  = "329930151578"
    prod        = "838547582458"
    platform    = "916521377677"
    development = "737498657979"
  }

  # user key => { account name => permission set }
  access = {
    ops = { management = "Admin", prod = "Admin", platform = "Admin", development = "Admin" }
  }
  # Everyone in var.people gets this access; var.admin_people also get management and prod Admin.
  people_access = { prod = "ReadOnly", platform = "Admin", development = "Admin" }
  admin_access  = { management = "Admin", prod = "Admin" }
  assignments = merge([
    for user, grants in merge(local.access, {
      for k in keys(var.people) : k => merge(local.people_access, contains(var.admin_people, k) ? local.admin_access : {})
    }) : {
      for account, set in grants : "${user}/${account}" => { user = user, account = account, set = set }
    }
  ]...)
}

resource "aws_ssoadmin_permission_set" "this" {
  for_each         = toset(["Admin", "ReadOnly"])
  name             = each.key
  instance_arn     = local.instance_arn
  session_duration = "PT8H"
}

resource "aws_ssoadmin_managed_policy_attachment" "this" {
  for_each = {
    Admin    = "arn:aws:iam::aws:policy/AdministratorAccess"
    ReadOnly = "arn:aws:iam::aws:policy/ReadOnlyAccess"
  }
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.key].arn
  managed_policy_arn = each.value
}

# The existing aws@tesserix.app user, made by AWS at signup.
data "aws_identitystore_user" "ops" {
  identity_store_id = local.identity_store_id
  alternate_identifier {
    unique_attribute {
      attribute_path  = "UserName"
      attribute_value = "aws@tesserix.app"
    }
  }
}

# People are invited from the Identity Center console ("Invite new team member"), which emails
# them a set-up link; users created through the API get no invitation and, in the current
# console, no way to set a password. Terraform only looks them up and grants access.
data "aws_identitystore_user" "people" {
  for_each          = var.people
  identity_store_id = local.identity_store_id
  alternate_identifier {
    unique_attribute {
      attribute_path  = "UserName"
      attribute_value = each.value.email
    }
  }
}

locals {
  user_ids = merge(
    { ops = data.aws_identitystore_user.ops.user_id },
    { for k, u in data.aws_identitystore_user.people : k => u.user_id },
  )
}

resource "aws_ssoadmin_account_assignment" "this" {
  for_each           = local.assignments
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.set].arn
  principal_type     = "USER"
  principal_id       = local.user_ids[each.value.user]
  target_type        = "AWS_ACCOUNT"
  target_id          = local.accounts[each.value.account]

  depends_on = [aws_ssoadmin_managed_policy_attachment.this]
}

mock_provider "aws" {}

variables {
  github_org   = "tesserix"
  repos        = ["mark8ly", "roamie"]
  environments = ["development"]
}

run "pin_immutable_roamie_and_keep_legacy_mark8ly" {
  command = apply
  variables {
    repository_subject_prefixes = {
      roamie = "repo:tesserix@263674381/roamie@1387237581"
    }
  }
  assert {
    condition = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
      "repo:tesserix/mark8ly:environment:development",
      "repo:tesserix@263674381/roamie@1387237581:environment:development",
    ]
    error_message = "Trust must admit only the exact repository identities and development environment."
  }
  assert {
    condition     = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "The audience must remain scoped to AWS STS."
  }
}

run "reject_wildcard_subject" {
  command = plan
  variables {
    repository_subject_prefixes = { roamie = "repo:tesserix@*/roamie@*" }
  }
  expect_failures = [var.repository_subject_prefixes]
}

run "reject_unlisted_repository" {
  command = plan
  variables {
    repository_subject_prefixes = { foreign = "repo:tesserix@263674381/foreign@123" }
  }
  expect_failures = [var.repository_subject_prefixes]
}

run "preserve_default_subjects" {
  command = apply
  assert {
    condition = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
      "repo:tesserix/mark8ly:environment:development",
      "repo:tesserix/roamie:environment:development",
    ]
    error_message = "Repositories without overrides must retain their configured name-based subjects."
  }
}

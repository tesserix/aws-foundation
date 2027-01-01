mock_provider "aws" {
  alias = "prod"
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}
mock_provider "aws" {
  alias = "platform"
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}
mock_provider "aws" {
  alias = "development"
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}
mock_provider "aws" {
  alias = "clients"
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}
mock_provider "cloudflare" {}

override_data {
  target = data.aws_ssm_parameter.shared_development_vpc
  values = { value = "vpc-synthetic" }
}

override_resource {
  target = aws_route53_zone.roamie_development_dns
  values = { name_servers = ["ns-1.example", "ns-2.example", "ns-3.example", "ns-4.example"] }
}

override_resource {
  target = aws_route53_zone.kora_development_dns
  values = { name_servers = ["ns-1.example", "ns-2.example", "ns-3.example", "ns-4.example"] }
}

override_resource {
  target = cloudflare_dns_record.roamie_development_delegation
  values = {}
}

run "clients_role_trusts_only_yes_hospital_production" {
  command = plan
  assert {
    condition = module.github_clients.subjects == [
      "repo:tesserix@263674381/yes-hospital@1143152479:environment:production",
    ]
    error_message = "The clients deploy role must trust only YES Hospital's production environment."
  }
}

run "prod_role_no_longer_trusts_yes_hospital" {
  command = plan
  assert {
    condition = module.github_prod.subjects == [
      "repo:tesserix/mark8ly:environment:production",
    ]
    error_message = "Prod must trust only mark8ly; YES Hospital deploys to the clients account."
  }
}

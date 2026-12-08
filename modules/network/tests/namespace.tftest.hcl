mock_provider "aws" {}
mock_provider "cloudinit" {}
override_module {
  target = module.vpc
  outputs = {
    vpc_id                  = "vpc-0123456789abcdef0"
    public_subnets          = ["subnet-00000000000000001", "subnet-00000000000000002"]
    private_subnets         = ["subnet-00000000000000003", "subnet-00000000000000004"]
    private_route_table_ids = ["rtb-00000000000000001", "rtb-00000000000000002"]
  }
}
override_module {
  target  = module.nat
  outputs = { security_group_id = "sg-0123456789abcdef0" }
}
variables {
  name = "development-shared"
  cidr = "10.40.0.0/16"
}
run "parallel_metadata_never_overwrites_existing_consumers" {
  command = plan
  variables {
    parameter_prefix = "/platform/development-next/network"
  }
  assert {
    condition     = aws_ssm_parameter.vpc_id.name == "/platform/development-next/network/vpc-id" && aws_ssm_parameter.private_subnet_ids.name == "/platform/development-next/network/private-subnet-ids"
    error_message = "The parallel network must have its own metadata namespace."
  }
}
run "existing_network_contract_is_unchanged" {
  command = plan
  assert {
    condition     = aws_ssm_parameter.vpc_id.name == "/platform/network/vpc-id" && aws_ssm_parameter.private_subnet_ids.name == "/platform/network/private-subnet-ids"
    error_message = "The default must preserve the existing product network contract."
  }
}

mock_provider "aws" {}
mock_provider "cloudinit" {}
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
    condition     = aws_ssm_parameter.vpc_id.name == "/platform/network/vpc-id" && aws_ssm_parameter.private_subnet_ids.name == "/platform/network/private-subnet-ids" && module.vpc.azs == tolist(["ap-south-1a", "ap-south-1b"])
    error_message = "The default must preserve the existing product network contract."
  }
}

run "adds_capacity_zone_without_reordering_existing_subnets" {
  command = plan
  variables {
    availability_zones = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
  }
  assert {
    condition     = module.vpc.azs == tolist(["ap-south-1a", "ap-south-1b", "ap-south-1c"]) && length(module.vpc.private_subnets) == 3 && length(module.vpc.public_subnets) == 3
    error_message = "Append capacity zone without reordering: zones=${jsonencode(module.vpc.azs)}, private=${length(module.vpc.private_subnets)}, public=${length(module.vpc.public_subnets)}."
  }
}

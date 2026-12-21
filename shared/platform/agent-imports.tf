# Created during the Platform bootstrap. Adopt in the existing shared stack.
import {
  to = aws_ecr_repository.gateway
  id = "agentgateway-adapter"
}
import {
  to = aws_ecr_repository.registry
  id = "agentic-registry"
}
import {
  to = aws_security_group.client["agentic-registry"]
  id = "sg-07802d4bd2236b7ad"
}
import {
  to = aws_ssm_parameter.client["agentic-registry"]
  id = "/platform/postgres/clients/agentic-registry/security-group-id"
}
import {
  to = aws_security_group.client["agentgateway"]
  id = "sg-0dd72e84c0ab5121b"
}
import {
  to = aws_ssm_parameter.client["agentgateway"]
  id = "/platform/postgres/clients/agentgateway/security-group-id"
}

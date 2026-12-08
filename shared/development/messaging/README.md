# Shared development email credential

This root owns the development Secrets Manager secret and publishes its ARN at
`/platform/development/messaging/resend-api-key-arn`. Mark8ly and Roamie reference
that one secret using narrowly scoped runtime roles. Production is unaffected.

The existing shared Resend sending credential comes from the OpenBao-synced
`mark8ly/mark8ly-resend` Kubernetes secret (`RESEND_API_KEY`), whose external
secret points to `homechef/homechef-api/fe3dr-resend-api-key`. Copy its value
in memory with authenticated APIs. Never pass the value on the command line,
print it, commit it, or put a secret version in Terraform state.

Keep the product recipient allowlists. Credential sharing does not authorize
email to copied customer addresses. Update the shared secret only when its source
changes; consumers load it at process startup (Lambda cache and ECS injection).

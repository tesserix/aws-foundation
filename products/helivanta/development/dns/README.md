# Helivanta shared development DNS

This independent foundation state owns the public `dev.helivanta.app` Route 53
zone, four unproxied NS records in Cloudflare zone
`e76d96d83878f5121cd527d34da713d7`, and its nonsecret SSM contract:
`/platform/dns/helivanta-development/{name-servers,zone-id}`. It runs in development
account `737498657979`, region `ap-south-1`, using the existing encrypted locked
shared backend. It creates no VPC, RDS, public compute or product data store.

The production `helivanta.app` Cloudflare tunnel remains untouched. The product
runtime must consume the delegated zone metadata and own its certificate and
actual service alias records. Delegation alone does not make HTTPS work: publish
the application alias only after its real AWS runtime is healthy and accepted.
Do not point dev to a placeholder or the existing GKE tunnel to imply migration.
The new public hosted zone costs approximately USD 0.50/month plus DNS queries.

Use verified dev AWS credentials and the authorized Cloudflare DNS token through
the provider environment, never literals, arguments or committed tfvars. Review
and capture a saved plan before applying. The expected initial plan contains one
zone, four parent NS records and two SSM parameters; no existing-resource
deletion/update. Keep raw state/plans/logs private. Product teardown must never
destroy this foundation zone or its shared backend.

Run `terraform init`, `terraform fmt -check`, `terraform validate` and
`terraform test`. Tests mock both providers and prove exact-domain delegation,
matching nameservers, scoped metadata and rejection of another AWS account.

This reactivates the retained foundation owner at state key
`products/helivanta/development/dns.tfstate`. The previous zone was retired; its
old zone ID and nameservers are historical and must not be reused.

# Helivanta development DNS

This foundation-owned Terraform state manages only the public
`dev.helivanta.app` hosted zone and two non-secret SSM metadata parameters in
development account `737498657979`. It uses the existing encrypted shared state
bucket with the separate key `products/helivanta/development/dns.tfstate`.
It does not own `helivanta.app`, the parent Cloudflare zone, application records,
certificates, runtime, shared RDS or shared network resources.

After hosted checks pass, verify the dev SSO identity and review a saved plan
expecting exactly three creates. Apply only that plan. Publish the four returned
name servers as the `dev` NS record in the parent Cloudflare zone. Preserve all
existing parent/apex records. Verify delegation against the authoritative parent
and public resolvers before requesting a certificate or pointing application
traffic at an edge distribution. A hosted zone without delegation is not live
DNS, and delegated DNS without an app is not a completed dev deployment.

Consumers read `/platform/dns/helivanta-development/zone-id` and the JSON array
at `/platform/dns/helivanta-development/name-servers`. Product runtime teardown
retains this zone, its metadata and state. `prevent_destroy` protects all three
resources, and `force_destroy=false` prevents erasing application records.
Changing or deleting the delegated zone needs a named action and captures of
the zone, records, delegation and state before modifying those guards.

The focused workflow runs mocked Terraform tests with no AWS credentials. It
checks the exact public development domain, product-specific metadata and
wrong-account refusal. Live delegation, certificate and HTTPS acceptance are
separate checks; no production DNS change is authorized by this stack.

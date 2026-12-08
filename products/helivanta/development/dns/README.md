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

## Live record — 2026-12-08

Source `13bbb2e06a1d58c18b0db504942724722bb2c334` passed the
[hosted DNS checks](https://github.com/tesserix/aws-foundation/actions/runs/47977545903)
with two mocked cases. The saved real plan was applied through the verified dev
SSO profile: three creates, zero changes and zero deletions. AWS confirms public
zone `Z02669133AFNK6NM985YO` for `dev.helivanta.app.` and versioned SSE-KMS state
under the exact backend key above. The shared Postgres workflow also passed at
the same source revision; neither apply modified Postgres or Mark8ly.

Parent delegation requires an NS record named `dev` in `helivanta.app`:

- `ns-1164.awsdns-17.org`
- `ns-1679.awsdns-17.co.uk`
- `ns-248.awsdns-31.com`
- `ns-822.awsdns-38.net`

Cloudflare is signed out in the available Chrome session; user sign-in was
requested. `dig +short NS dev.helivanta.app` returned no records after creation.
Parent delegation, certificate, edge runtime and application HTTPS remain
unverified. No parent/apex record has been changed.

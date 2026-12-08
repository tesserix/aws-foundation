# Roamie development DNS

The authoritative parent is Cloudflare `tesserix.app`; production uses a wildcard
CNAME to the existing tunnel. Roamie's production API is `roamie-api.tesserix.app`.

Development uses `dev-roamie-api.tesserix.app`. Do not delegate beneath
`roamie-api.tesserix.app`: creating an empty nonterminal can suppress the wildcard
that currently resolves the production API. Only four new, DNS-only NS records at
`dev-roamie-api.tesserix.app` are needed in the Cloudflare parent.

The zone belongs in `accounts/main.tf`, beside the existing development zone.
Apply it through the existing accounts Terraform state in management account
`329930151578`; do not initialize a new empty accounts state. The development
SSO profile is authenticated, but this workstation currently has no valid
management-account profile and no `tesserix-mgmt` profile. Foundation state access
must be restored before applying the zone and OIDC trust change through Terraform.

The parent NS records should be created only after reading the actual four
Route 53 nameservers from the new zone. Keep them DNS-only. Do not change the
apex, wildcard, existing production records or Helivanta records.

The owner approved commits/pushes, the dev deployment and the named Roamie dev
database initialization/migration. The current SSO session is not assigned the
management account; the authenticated development Admin role is the boundary for
these scoped operations. Apply the committed role-trust/DNS definitions only in
account `737498657979`, and record the actual new resource IDs in Terraform
import blocks. The next authorized accounts-state apply will adopt the DNS
resources. Do not replace/reinitialize the accounts state. Cloudflare DNS uses
the provider's `CLOUDFLARE_API_TOKEN` environment credential; no values are stored
in source, variable files or state configuration.

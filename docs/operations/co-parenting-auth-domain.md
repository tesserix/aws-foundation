# Co-parenting development sign-in address

The dedicated branded Cognito domain is auth.co-parenting-dev.tesserix.app.
Swagger stays at co-parenting-dev.tesserix.app and returns to /callback; native
OAuth returns to commonground://auth. The Google web client must allow
https://auth.co-parenting-dev.tesserix.app/oauth2/idpresponse. This callback was
added through the Google Auth Platform console on 11 December 2026; the old
callback remains available during cutover. No OAuth client secret was changed.

Cognito requires the custom-domain TLS certificate in us-east-1. The user pool,
Lambdas, SQL and product subnets remain in ap-south-1/account 737498657979. The
custom hostname resolves through the existing delegated Route53 product zone.

Provision with use_custom_auth_domain=false, validate certificate/domain/DNS,
then set use_custom_auth_domain=true to switch hosted API OAuth redirects and
published mobile configuration. Do not interleave Lambda configuration updates
with an active application release. Keep the prefix domain during cutover. A
custom domain improves the service hostname; OAuth query parameters remain
required for PKCE, CSRF protection and protocol state.

Google's OAuth configuration is external to Terraform. The existing AWS secret
contains a historical client export; redirect URIs in that export are not the
live Google source of truth. Runtime secret values remain in Secrets Manager.

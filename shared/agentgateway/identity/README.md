# Platform identity

The tesserix-platform-agents CloudFormation stack is in Platform account
916521377677 in ap-south-1. Run `node --test access.test.cjs` and use
`python3 render.py` to render the template before validation. The template
requires CAPABILITY_IAM and the private Allowed parameter with two comma-separated
Google addresses. Keep the previous parameter on updates. Never commit
the allowlist, app secrets, tokens or a rendered change set.

The only Google redirect URI is
`https://tesserix-platform-agents.auth.ap-south-1.amazoncognito.com/oauth2/idpresponse`.
Store the dedicated Web application client_id and client_secret in the Platform
secret platform/agents-google. Set GoogleEnabled to true only after verifying
this callback. The Google-only code flow sends both service hosts through
the ALB callback /oauth2/idpresponse. Verify the returned BrowserId is the
Terraform browser_client_id. Forward neither Google credentials nor client
secrets to the browser. Test both approved accounts, an unlisted identity and
session refresh before general use.

The ProbeId is for acceptance only. Provision separate machine clients per
agent and environment. Request only agentgateway/invoke at the Cognito
domain /oauth2/token with client_credentials. Only approved client IDs
belong in clients. The proxy enforces token_use, scope, signature, issuer,
expiry and client_id. The publisher uses a separate GitHub workflow token
and tenant credential. It never receives a gateway machine credential.

## Roamie clients and HTTPS activation

Run `python3 clients.test.py` and render `python3 clients.py` for the
tesserix-roamie-agent-clients CloudFormation stack. Validate the account,
pool and region before deploying. The ten app clients have separate secrets
at platform/agents/production/ followed by the agent name. The consumer
must use its own identity and the model base https://agentgateway.tesserix.app/v1.
No secret values belong in Terraform input or state. Verify a valid but
unlisted client receives HTTP 403 before registering IDs. Add the client IDs
to the gateway allowlist using a rolling update, then verify signed inference.

Enable public_https only after testing the origin. This flag opens HTTPS
on port 443 through the regional WAF. Browser GET requests require Cognito.
Model POSTs require an approved machine token. The GitHub publisher
has a separate switch for port 8443. Keep the probe addresses for staging.

### Kora development API

Same shape as production but under the Kora name, in its own stack so the two never share a lifecycle.
Render `tesserix-kora-api-client-development` with
`python3 clients.py --development-api` in Platform (916521377677, ap-south-1),
then seed it with `uv run --no-project --with boto3 python initialize_api.py development`.
The reader `kora-development-gateway-reader` accepts only the development
account's `kora-development-api` role. Add the ApiClient ID as
`clients["kora-api-development"]` in the Solo deployment. Development calls
use the same gateway, quotas and model billing as production.

### Roamie production API

Keep the specialist clients in their existing stack. Render the separate
`tesserix-roamie-api-client` CloudFormation stack with
`python3 clients.py --production-api` in Platform (916521377677, ap-south-1).
Review IAM changes before applying. Run `uv run --no-project --with boto3 python initialize_api.py`
under the Platform administrator identity to seed an empty credential or
verify the existing value. Never export that secret into Terraform or GitHub.

Include the stack's ApiClient physical ID as `clients["roamie-api-production"]`
in the Solo deployment along with existing clients. Keep the adapter pinned by
digest. The scoped reader accepts only Production's roamie-production-api role.
Verify structured vertex-chat requests and denial of other models after both
ECS tasks have completed deployment. During a mixed revision rollout the old
tasks reject the new identity.

## PawSense

Use a separate reviewed stack from `pawsense.yaml` in the platform account.
Map only its client ID to `pawsense-api-production` in Solo clients. Copy the ID
and generated secret privately into the PawSense production OpenBao namespace.
Never return the secret as a stack output. Rotate only through an approved change.
Activate after the regional model bindings, image contract, logging and quotas
are verified. Only the API may request this grant. Customer tokens stay in PawSense.

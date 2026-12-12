# Development invitation email

Common Ground uses a provider-independent Go sender with SES and Resend adapters.
The development provider is `resend` while SES ap-south-1 remains sandboxed.
The sender is `Common Ground <noreply@tesserix.app>`.

`email.tf` owns the provider selection, one protected Secrets Manager reference,
worker-only access and a bounded scheduled email invocation. Runtime credentials
are not in Terraform state. After creating the empty secret, initialize it once:

```
python3 scripts/seed-co-parenting-email.py --source /tmp/secret
```

The script verifies account 737498657979, accepts a plain key or recognized
JSON/dotenv field, withholds values and refuses to replace an initialized secret.
Credential rotation requires separate named approval. Never add its source file
to the repository or mobile configuration.

Changing `email_provider` affects queued jobs only. A worker pins a job to its
provider before sending. SES uses IAM with the exact tesserix.app identity and
noreply sender condition; verify that domain and obtain SES production access
before selecting SES for arbitrary recipients. There is no automatic failover.

The Go migration `0009_parent_directory_email.sql` in the application repository
owns durable jobs and least-privilege SQL grants. Apply it with named migration
approval before deploying the API and worker. Email states distinguish provider
acceptance from inbox delivery. Interrupted/ambiguous sends remain unknown and
require provider reconciliation; never blindly replay them or change providers.

Verified 12 December 2026: Terraform workflow tests (two passed), validation,
scoped development plan (three additions, one in-place update, no deletion),
Secrets Manager initialization and worker configuration applied. A rebuilt ZIP
changed during the first saved plan; Terraform rejected the inconsistent local
file hash. A fresh scoped plan against the finished artifacts applied the two
remaining changes. Existing Cognito configuration and unrelated live resources
were excluded from this targeted increment.

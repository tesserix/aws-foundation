# Public repository workflow verification — 2026-12-12

The owner explicitly requested making `tesserix/aws-foundation` public and running
GitHub delivery. Public visibility was verified through the GitHub API. Required
production reviewer Sam123ben is now configured successfully, with main-only
branch restriction. No production apply, SCP or DNS change was authorized by
this visibility request.

Before publication, `gitleaks git --redact` scanned local reachable history. Its
single generic-key finding was reviewed as a KMS key UUID identifier, not a
credential. The redacted report remains outside Git at
`/private/tmp/aws-foundation-public-secret-scan.json`.

Run https://github.com/tesserix/aws-foundation/actions/runs/48955767882 established
that hosted runners start after public visibility. Runtime build, Node tests,
audit and Python tests passed. Terraform validation failed because Linux provider
packages did not match the platform hashes recorded in the dependency locks. The
run was subsequently cancelled while public-artifact protection was added; the
checksum failures occurred before cancellation and were real failures.

Regenerate all six affected stacks' locks with:

```
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64
```

This retains pinned versions and signed release checksums and adds Linux package
hashes. It does not bypass `-lockfile=readonly` or disable provider verification.
The PR and post-merge hosted runs provide acceptance for Linux validation.

Plan artifacts are encrypted with GnuPG AES-256 before public artifact upload.
A newly generated `AGENTGATEWAY_PLAN_ENCRYPTION_KEY` repository Actions secret holds
the key. No plaintext plan or key was published. A synthetic GnuPG encryption /
decryption round trip passed, and a wrong key was rejected. `actionlint` and the
17 focused Python tests passed locally; these checks do not prove cloud bootstrap
or production gateway acceptance. Bootstrap CI role trust, state access and full
production configuration remain separate prerequisites.

# Cutover runbook

Copy into the product runbook and fill in the product's commands. Rehearse it on development
(phase 9) before running it on prod. Write the measured duration next to each step.

## Days before

- [ ] Rehearsal done; durations recorded; the freeze window fits them with margin.
- [ ] DNS TTLs for every hostname that moves lowered to 60 s, at least one old TTL before.
- [ ] Prod stack deployed, parameters in place, alarms live, SES production access granted
      (or Resend confirmed as the sender).
- [ ] Secrets copied unchanged from OpenBao to prod SSM; nothing rotated.
- [ ] Data that the app keeps in OpenBao by reference (tenant credentials) converted to the form
      AWS reads (mark8ly: `carrier-secrets-backfill -to=inline` on GKE).
- [ ] Users told about the window if there's visible downtime.
- [ ] Rollback steps written below with real hostnames and values.

## Freeze

1. Put GKE in read-only/maintenance mode (or scale writers to zero). Note the time.
2. Pause GKE crons and outbox drainers so nothing sends twice.
3. Re-run any tenant-credential conversion that GKE may have undone since the last run.

## Copy

4. `pg_dump --no-owner --no-privileges` each database; restore into RDS as described in the
   product runbook; re-run grants.
5. Compare row counts per table with the source. Stop if they differ.
6. Sync media (only what changed since the rehearsal copy); rewrite stored URLs.
7. Run migrations; expect nothing to apply.

## Switch

8. Start AWS workers (Backend task); confirm crons registered.
9. Move DNS records to the AWS targets (CloudFront, the Router). Keep Cloudflare proxy settings as
   they were unless the runbook says otherwise.
10. Re-point provider webhooks (payments, Resend, shipping) to the AWS URLs. Runtime-registered
    webhooks: confirm the prod public base URL is set so the app re-registers correctly.
11. Flip mobile config if the apps read the API host remotely.

## Check

- [ ] Each public hostname serves from AWS (`curl -sI`, CloudFront headers).
- [ ] Sign in as each role.
- [ ] A real password reset email arrives.
- [ ] A test order with a real payment method in test mode, or a small live one, completes; its
      webhook is received; its emails arrive.
- [ ] Resend dashboard: deliveries 200 to the AWS webhook.
- [ ] No 5xx spike, no alarm firing, no "disabled"/"not configured" in startup logs.
- [ ] GKE is receiving no traffic (ingress logs flat).

## Rollback

Decide the cut-off point in advance (usually: any check above fails and can't be fixed within
30 minutes).

1. DNS back to GKE targets (TTL is 60 s).
2. Webhooks back to GKE URLs.
3. Take GKE out of read-only; resume its crons.
4. Writes made on AWS during the window are lost unless copied back; record them from the AWS
   database before tearing anything down.

## After

- Soak period (at least 7 days) with GKE scaled down but intact.
- Then [phase 11](03-phases.md#11-gke-removal).
- Update this runbook in the playbook with anything the cutover taught us.

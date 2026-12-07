# Moving a product from GKE to AWS

The playbook every Tesserix product follows to leave the GKE cluster. It is written from
mark8ly, the first product moved, and grows with each product after it.

| Doc | Use it for |
|---|---|
| [00-principles.md](00-principles.md) | The rules that hold for every product. Read first. |
| [01-inventory.md](01-inventory.md) | Template: fill in for the product before any infra. |
| [02-target-patterns.md](02-target-patterns.md) | What each GKE piece becomes on AWS, with the SST shape. |
| [03-phases.md](03-phases.md) | The order of work and the exit check for each phase. |
| [04-cutover-runbook.md](04-cutover-runbook.md) | Rehearsal, the cutover itself, rollback, GKE removal. |
| [05-gotchas.md](05-gotchas.md) | What bit us, so it doesn't bite the next product. |

## Order

| # | Product | State | Runbook |
|---|---|---|---|
| 1 | mark8ly | development live on AWS; mobile sign-in, prod and cutover left | `mark8ly/docs/aws-migration.md` |
| 2 | roamie | not started | |
| 3 | kora | not started | |
| 4 | helivanta | not started; align with its R0–R4 releases | |
| 5 | homechef | not started; parked on GKE, volumes only in snapshots | |

A product may start its inventory and development stack while the one before it is still
moving. It does not cut over until the one before it has cut over and its runbook is updated
with what the cutover taught us.

## Per-product runbook

Each product keeps `docs/aws-migration.md` in its own repo:

1. The filled-in [inventory](01-inventory.md).
2. Decisions that differ from [02-target-patterns.md](02-target-patterns.md), each with its reason.
3. Phase status against [03-phases.md](03-phases.md), with dates.
4. Its own cutover checklist, copied from [04-cutover-runbook.md](04-cutover-runbook.md) and
   filled in.

When a product finds something every product will meet, it goes into this playbook, not only
into the product's runbook.

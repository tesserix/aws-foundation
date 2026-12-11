# Co-parenting development delivery

AWS account 737498657979, ap-south-1. Runtime uses the existing shared VPC and
dedicated co-parenting private subnets. All resources inherit product,
environment and cost-center tags. Application design and SQL are owned by
kushwaha-samyak/co-parenting, docs/architecture/durable-workflows.md.

Bootstrap with enable_workflows=false and the five tested Lambda ZIPs. Provision
only co_parenting_worker through the repository-owned provision command; do not
rotate app/migrator credentials. Release migration 0005 before worker/starter/API
code. Verify checksums/grants before enabling the schedule and queue mapping.
Subsequent application releases use the serialized GitHub development workflow.

SNS FIFO carries event references only, with SQS as its sole subscription. SQS
retains encrypted jobs and processing/publication DLQs for fourteen days. The
Standard state machine uses bounded jittered retries. Database leases recover
unknown publish/start outcomes, and exhausted events remain in PostgreSQL.

CloudWatch alarms cover both DLQs, queue age, failed/old outbox rows and Lambda
errors. Alarm state is visible in CloudWatch; no email/SMS subscription or alarm
action destination is configured. Lambda/Step Functions logs retain one day;
execution data is excluded from workflow logs. Standard execution history still
contains event references. Watch durable backlog metrics, not logs alone.

For a failed database event, invoke the private delivery Lambda with
{"action":"redrive","eventId":"<positive event id>"}, then dispatch. Only
redrive after diagnosing the failure. Attempts remain monotonic; projection
inserts remain idempotent. For a processing DLQ, diagnose poison/schema/IAM
failures first and use SQS managed redrive to the original queue with a bounded
rate. Publication DLQ payloads may contain SNS envelopes; re-publish only the
validated eventId/attempt body. Never redrive arbitrary payloads into application
HTTP routes. No automatic deletion or compensating business action is performed.

No database down migration or infrastructure destruction is part of rollback.
Disable enable_workflows to pause delivery while retaining events; fix forward
and verify before resuming. Existing API writes continue to append SQL events.
For cleanup, retention policy changes or destruction obtain specific approval.

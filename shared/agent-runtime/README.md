# Platform agent runtime

Use [Platform agents start / stop](https://github.com/tesserix/aws-foundation/actions/workflows/platform-agents-runtime.yml)
on main. Choose status to inspect both services, start for two tasks each, or
stop for zero. Wait for the job to verify the counts before using the endpoints.
If a job fails, check the ECS service events in the agentgateway-mumbai cluster
in Platform Mumbai and rerun status. A repeat start or stop is safe.

EventBridge Scheduler invokes the same controller at 23:00 and 23:30 every
day in Australia/Melbourne, including daylight saving. A start during that
window can be reversed. There is no scheduled start. The ALB, shared database
and network stay online and continue to incur costs. Requests may return 503
while stopped. Product devtest workflows do not control these services.

Render with `python3 shared/agent-runtime/render.py > /tmp/platform-runtime.yaml`.
Deploy the rendered CloudFormation template as tesserix-platform-agents-runtime
in 916521377677, ap-south-1 with CAPABILITY_NAMED_IAM. Terraform initializes
new services with two tasks and leaves subsequent counts to the controller.

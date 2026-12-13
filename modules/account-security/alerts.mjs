export function createNotifier(publish, {topicArn, accountId}) {
  if (!/^\d{12}$/.test(accountId) || !topicArn?.startsWith(`arn:aws:sns:ap-south-1:${accountId}:`)) {
    throw new Error('Invalid security notification configuration');
  }
  return async event => {
    if (event?.account !== accountId || event.region !== 'ap-south-1' || !['aws.guardduty', 'aws.access-analyzer'].includes(event.source)) {
      throw new Error('Unexpected security event origin');
    }
    const detail = event.detail ?? {};
    const text = value => typeof value === 'string' ? value.slice(0, 256) : undefined;
    const message = {
      account: accountId, region: 'ap-south-1', source: event.source,
      eventId: text(event.id), time: text(event.time), findingId: text(detail.id),
      type: text(detail.type), status: text(detail.status),
      severity: typeof detail.severity === 'number' ? detail.severity : undefined,
    };
    try {
      await publish({TopicArn: topicArn, Subject: `AWS security finding in ${accountId}`, Message: JSON.stringify(message)});
    } catch {
      throw new Error('Security notification delivery failed');
    }
  };
}

export async function handler(event) {
  if (process.env.NOTIFICATIONS_ENABLED !== 'true') return {status: 'notifications-paused'};
  const {SNSClient, PublishCommand} = await import('@aws-sdk/client-sns');
  const client = new SNSClient({region: 'ap-south-1', maxAttempts: 2});
  const notify = createNotifier(
    message => client.send(new PublishCommand(message), {abortSignal: AbortSignal.timeout(5000)}),
    {topicArn: process.env.TOPIC_ARN, accountId: process.env.ACCOUNT_ID},
  );
  await notify(event);
}

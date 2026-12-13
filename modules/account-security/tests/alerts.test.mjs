import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createNotifier, handler} from '../alerts.mjs';

test('paused notifications do not load a publisher or send queued emails', async t => {
  const previous = process.env.NOTIFICATIONS_ENABLED;
  process.env.NOTIFICATIONS_ENABLED = 'false';
  t.after(() => {
    if (previous === undefined) delete process.env.NOTIFICATIONS_ENABLED;
    else process.env.NOTIFICATIONS_ENABLED = previous;
  });
  assert.deepEqual(await handler({source: 'aws.access-analyzer'}), {status: 'notifications-paused'});
});

test('security email contains finding metadata and never raw finding payloads', async () => {
  const published = [];
  const notify = createNotifier(async message => published.push(message), {
    topicArn: 'arn:aws:sns:ap-south-1:123456789012:account-security-alerts',
    accountId: '123456789012',
  });
  await notify({
    account: '123456789012', region: 'ap-south-1', source: 'aws.guardduty',
    id: 'event-id', time: '2026-12-13T00:00:00Z',
    detail: {id: 'finding-id', type: 'UnauthorizedAccess:IAMUser', severity: 8, title: 'private payload', resource: {secret: 'private payload'}},
  });
  assert.equal(published.length, 1);
  assert.equal(published[0].TopicArn, 'arn:aws:sns:ap-south-1:123456789012:account-security-alerts');
  const body = JSON.parse(published[0].Message);
  assert.equal(body.findingId, 'finding-id');
  assert.equal(body.severity, 8);
  assert.equal(body.account, '123456789012');
  assert.ok(!JSON.stringify(published).includes('private payload'));
});

test('refuses foreign accounts and unexpected sources without publishing', async () => {
  const notify = createNotifier(() => assert.fail('must not publish'), {
    topicArn: 'arn:aws:sns:ap-south-1:123456789012:account-security-alerts', accountId: '123456789012',
  });
  for (const event of [
    {account: '999999999999', source: 'aws.guardduty', region: 'ap-south-1'},
    {account: '123456789012', source: 'untrusted', region: 'ap-south-1'},
    {account: '123456789012', source: 'aws.guardduty', region: 'us-east-1'},
  ]) await assert.rejects(notify(event), /Unexpected security event origin/);
});

test('delivery failure is retryable and never exposes provider diagnostics', async () => {
  const notify = createNotifier(async () => { throw new Error('private provider payload'); }, {
    topicArn: 'arn:aws:sns:ap-south-1:123456789012:account-security-alerts', accountId: '123456789012',
  });
  await assert.rejects(notify({account: '123456789012', region: 'ap-south-1', source: 'aws.access-analyzer', detail: {id: 'test', status: 'ACTIVE'}}),
    error => error.message === 'Security notification delivery failed' && !error.cause);
});

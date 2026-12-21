import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { handler } from './solo.mjs';
import { capacity } from './controls.mjs';

test('per-client and task capacity is reclaimed exactly once', () => {
  const enter = capacity(1, 2);
  const release = enter('a');
  assert.equal(enter('a'), null);
  const second = enter('b');
  assert.equal(enter('c'), null);
  release();
  release();
  assert.ok(enter('c'));
  assert.equal(enter('d'), null);
  second();
  assert.ok(enter('d'));
});

test('verified identities, constrained evaluation and metadata-only audit', async (t) => {
  const calls = [],
    events = [];
  const server = createServer(
    handler(
      false,
      async (_, options) => {
        calls.push(JSON.parse(options.body));
        return Response.json({ choices: [{ message: { content: 'Synthetic answer' } }] });
      },
      undefined,
      async () => false,
      async (bearer) => ({ 'Bearer synthetic': 'probe', 'Bearer product': 'roamie-food' })[bearer],
      (event) => events.push(event),
    ),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const chat = async (model, content, auth = 'synthetic', extra = {}) =>
    fetch('http://127.0.0.1:' + server.address().port + '/v1/chat/completions', {
      method: 'POST',
      headers: {
        authorization: 'Bearer ' + auth,
        'content-type': 'application/json',
        'x-request-id': 'untrusted',
      },
      body: JSON.stringify({
        model,
        messages: [{ role: 'user', content }],
        max_tokens: 128,
        ...extra,
      }),
    });
  assert.equal((await chat('bedrock-chat', 'private', 'unknown')).status, 401);
  for (const content of [[{ type: 'image_url' }], '-----BEGIN PRIVATE KEY-----', '', null])
    assert.equal((await chat('vertex-chat', content)).status, 400);
  assert.equal(
    (await chat('vertex-chat', 'private', 'synthetic', { temperature: -1 })).status,
    400,
  );
  for (const model of ['coparenting-eval', 'compliance-review']) {
    assert.equal((await chat(model, 'private', 'product')).status, 403);
    assert.equal((await chat(model, 'private', 'synthetic', { stream: true })).status, 400);
  }
  assert.equal((await chat('coparenting-eval', 'private')).status, 400);
  assert.equal((await chat('compliance-review', 'example@example.org')).status, 400);
  assert.equal(calls.length, 0);
  const result = await chat('coparenting-eval', 'schedule-change');
  assert.equal(result.status, 200);
  assert.match(calls[0].messages.at(-1).content, /Friday/);
  assert.equal(events.at(-1).requestId, result.headers.get('x-request-id'));
  assert.equal(events.at(-1).actor, 'probe');
  assert.equal((await chat('compliance-review', 'private')).status, 200);
  assert.match(calls[1].messages[0].content, /evidence/);
  assert.equal(events.length, 14);
  assert.doesNotMatch(
    JSON.stringify(events),
    /private|synthetic|answer|untrusted|unknown|example@/i,
  );
});

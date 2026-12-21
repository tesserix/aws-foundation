import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { handler } from './solo.mjs';

test('only bounded chat reaches the gateway, with no spoofed client attribution', async (t) => {
  const calls = [];
  const server = createServer(
    handler(false, async (url, options) => {
      calls.push({ url, options });
      return new Response('ok');
    }),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const send = (model, max_tokens) =>
    fetch('http://127.0.0.1:' + server.address().port + '/v1/chat/completions', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: 'Bearer synthetic',
        'x-client-id': 'forged',
      },
      body: JSON.stringify({ model, max_tokens, messages: [{ role: 'user', content: 'hello' }] }),
    });
  for (const args of [
    ['unknown', 10],
    ['bedrock-chat', 4097],
    ['vertex-chat', 0],
    ['vertex-chat', undefined],
  ]) {
    assert.equal((await send(...args)).status, 400);
  }
  assert.equal(calls.length, 0);
  for (const model of ['bedrock-chat', 'vertex-chat']) assert.equal((await send(model, 16)).status, 200);
  assert.equal(calls.length, 2);
  assert.equal(calls[0].url, 'http://127.0.0.1:4000/v1/chat/completions');
  assert.equal(calls[0].options.headers.authorization, 'Bearer synthetic');
  assert.equal(calls[0].options.headers['x-client-id'], undefined);
});

test('root reports readiness with no configuration or administration interface', async (t) => {
  let healthy = true;
  const server = createServer(
    handler(false, async (url) => {
      assert.equal(url, 'http://127.0.0.1:15021/healthz/ready');
      return new Response('private details', { status: healthy ? 200 : 503 });
    }),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const origin = 'http://127.0.0.1:' + server.address().port;
  const root = await fetch(origin);
  assert.equal(root.status, 200);
  assert.equal(await root.text(), '');
  healthy = false;
  assert.equal((await fetch(origin)).status, 503);
  assert.equal((await fetch(origin + '/ui')).status, 404);
});

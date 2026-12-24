import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import WebSocket from 'ws';
import { attachLive } from './live.mjs';
import { synthesize } from './speech.mjs';

const start = JSON.stringify({ mine: 'en', partner: 'hi' });
async function setup(t, options = {}) {
  const audit = [],
    server = createServer();
  const recognize = async (input, locale, partial) => {
    assert.equal(locale, 'en-US,hi-IN');
    let count = 0;
    for await (const frame of input) {
      assert.equal(frame.length, 3200);
      if (!count++) partial('private draft');
    }
    return 'private final';
  };
  attachLive(server, {
    authorize: async (token) => token === 'Bearer fixture',
    recognize,
    write: (r) => audit.push(r),
    ...options,
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const clients = [];
  t.after(() => {
    for (const s of clients) s.terminate();
    server.close();
  });
  const connect = (token = 'Bearer fixture') => {
    const ws = new WebSocket('ws://127.0.0.1:' + server.address().port + '/v1/roamie/live', {
      headers: { authorization: token },
    });
    clients.push(ws);
    return ws;
  };
  return { connect, audit };
}

test('two bounded turns share a socket, drafts precede finals, audit omits all content', async (t) => {
  const { connect, audit } = await setup(t);
  const ws = connect();
  await once(ws, 'open');
  for (let i = 0; i < 2; i++) {
    ws.send(start);
    ws.send(Buffer.alloc(3200));
    ws.send(Buffer.alloc(3200));
    assert.equal(JSON.parse((await once(ws, 'message'))[0]).partial, 'private draft');
    ws.send('end');
    assert.equal(JSON.parse((await once(ws, 'message'))[0]).final, 'private final');
  }
  assert.equal(audit.filter((r) => r.status === 200).length, 2);
  assert.equal(audit[0].audioMs, 200);
  assert.equal(audit[0].billableSeconds, 15);
  assert.doesNotMatch(JSON.stringify(audit), /private|fixture/);
});
test('bad authorization is rejected before upgrade', async (t) => {
  const { connect } = await setup(t);
  const ws = connect('Bearer denied');
  await assert.rejects(once(ws, 'open'), /401/);
});
test('quota is checked again before a second stream', async (t) => {
  let permits = 1;
  const { connect } = await setup(t, { authorize: async () => permits-- > 0 });
  const ws = connect();
  await once(ws, 'open');
  ws.send(start);
  ws.send(Buffer.alloc(3200));
  ws.send(Buffer.alloc(3200));
  await once(ws, 'message');
  ws.send('end');
  await once(ws, 'message');
  ws.send(start);
  ws.send(Buffer.alloc(3200));
  assert.equal((await once(ws, 'close'))[0], 1008);
});
for (const bad of ['{}', JSON.stringify({ mine: 'en', partner: 'en' }), Buffer.alloc(3199)])
  test('invalid input closes without recognition ' + bad.length, async (t) => {
    let calls = 0;
    const { connect } = await setup(t, {
      recognize: () => {
        calls++;
      },
    });
    const ws = connect();
    await once(ws, 'open');
    if (Buffer.isBuffer(bad)) ws.send(start);
    ws.send(bad);
    assert.equal((await once(ws, 'close'))[0], 1008);
    assert.equal(calls, 0);
  });
test('speech failover records both attempts and never retries a policy denial', async () => {
  for (const [code, count] of [
    [429, 2],
    [503, 2],
    [403, 1],
    [400, 1],
  ]) {
    const rows = [],
      urls = [];
    const response = await synthesize(
      { text: 'hello', voice: 'Sulafat' },
      'project',
      'token',
      async (url) => {
        urls.push(url);
        return urls.length === 1
          ? new Response('', { status: code })
          : Response.json({ usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 50 } });
      },
      new AbortController().signal,
      { requestId: 'id' },
      (row) => rows.push(row),
    );
    assert.equal(urls.length, count);
    assert.equal(rows.length, count);
    if (count === 2) {
      assert.match(urls[1], /flash-lite-tts/);
      assert.ok(rows[1].estimatedUsd > 0);
      assert.equal(response.status, 200);
    }
    assert.doesNotMatch(JSON.stringify(rows), /hello|Sulafat/);
  }
});

test('rejects excess live sockets and frees admission after a disconnect', async (t) => {
  const { connect } = await setup(t, { limit: 1 });
  const first = connect();
  await once(first, 'open');
  await assert.rejects(once(connect(), 'open'), /429/);
  first.close();
  await once(first, 'close');
  await once(connect(), 'open');
});

test('rapid audio bursts cancel the provider and never emit a final', async (t) => {
  let aborted = false;
  const { connect, audit } = await setup(t, {
    recognize: async (input, lang, partial, signal) => {
      signal.addEventListener('abort', () => {
        aborted = true;
      });
      for await (const frame of input) assert.equal(frame.length, 3200);
    },
  });
  const ws = connect();
  await once(ws, 'open');
  ws.send(start);
  for (let i = 0; i < 14; i++) ws.send(Buffer.alloc(3200));
  const [code] = await once(ws, 'close');
  assert.equal(code, 1008);
  assert.equal(aborted, true);
  assert.equal(audit.filter((r) => r.status === 200).length, 0);
});

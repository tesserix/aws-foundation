import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { handler as createHandler } from './solo.mjs';

const handler = (internal, send, token, verify) =>
  createHandler(internal, send, token, verify, async () => 'probe');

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
  for (const model of ['bedrock-chat', 'vertex-chat'])
    assert.equal((await send(model, 16)).status, 200);
  assert.equal(calls.length, 2);
  assert.equal(calls[0].url, 'http://127.0.0.1:4000/v1/chat/completions');
  assert.equal(calls[0].options.headers.authorization, 'Bearer synthetic');
  assert.equal(calls[0].options.headers['x-client-id'], undefined);
});

test('private probe reports readiness with no configuration or administration interface', async (t) => {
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
  const root = await fetch(origin + '/ready');
  assert.equal(root.status, 200);
  assert.equal(await root.text(), '');
  healthy = false;
  assert.equal((await fetch(origin + '/ready')).status, 503);
  assert.equal((await fetch(origin + '/ui')).status, 404);
});

test('console exposes only safe fields and rejects cross-origin tests', async (t) => {
  const server = createServer(
    handler(false, async (url) => {
      assert.equal(url, 'http://127.0.0.1:15000/api/config');
      return Response.json({
        llm: {
          models: [
            {
              name: 'vertex-chat',
              provider: 'openai',
              params: { model: 'google/test', baseUrl: 'private' },
              auth: 'private',
            },
          ],
          policies: { jwtAuth: 'private' },
        },
      });
    }),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const base = 'http://127.0.0.1:' + server.address().port;
  for (const path of [
    '/config_dump',
    '/console/api/config/raw',
    '/console/quitquitquit',
    '/console/assets/%2e%2e%2fsolo.mjs',
  ]) {
    assert.equal((await fetch(base + path)).status, path.endsWith('/raw') ? 403 : 404);
  }
  const cfg = await fetch(base + '/console/api/config');
  assert.equal(cfg.status, 403);
  assert.doesNotMatch(await cfg.text(), /private/);
  const denied = await fetch(base + '/console/chat', {
    method: 'POST',
    headers: { origin: 'https://other.example', 'x-amzn-oidc-accesstoken': 'bad' },
  });
  assert.equal(denied.status, 403);
});

test('only authenticated same-origin requests reach editable gateway resources', async (t) => {
  const calls = [];
  const server = createServer(
    handler(
      false,
      async (url, init) => {
        calls.push([url, init.method, init.headers]);
        return Response.json({ resources: [] });
      },
      undefined,
      async (req) => req.headers['x-amzn-oidc-data'] === 'signed',
    ),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const base = 'http://127.0.0.1:' + server.address().port + '/console/api/';
  const put = (path, auth = 'signed', origin = 'https://agentgateway.tesserix.app') =>
    fetch(base + path, {
      method: 'PUT',
      headers: {
        origin,
        'x-amzn-oidc-data': auth,
        'content-type': 'application/json',
        cookie: 'private',
      },
      body: JSON.stringify({
        resources: [
          {
            value: {
              name: 'test-alias',
              provider: 'bedrock',
              params: { awsRegion: 'ap-south-1' },
              auth: { aws: {} },
            },
          },
        ],
      }),
    });
  const resource = 'config/resources/llm.model';
  assert.equal((await put(resource, 'invalid')).status, 403);
  assert.equal((await put(resource, 'signed', 'https://other.example')).status, 403);
  for (const path of [
    'quitquitquit',
    'config/raw',
    'config/resources/llm.model/%2Flogging',
    'debug/tasks',
  ]) {
    assert.equal((await put(path)).status, 404);
  }
  assert.equal((await put(resource)).status, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0][0], 'http://127.0.0.1:15000/api/' + resource);
  assert.equal(calls[0][1], 'PUT');
  assert.equal(calls[0][2].cookie, undefined);
});

test('Mumbai aliases route by name and report uncached USD token rates', async (t) => {
  const cases = [
    ['bedrock-gpt-oss-120b', 'openai.gpt-oss-120b-1:0', 0.18, 0.71],
    ['bedrock-gemma-4b', 'google.gemma-3-4b-it', 0.05, 0.09],
    ['vertex-flash', 'google/gemini-3.5-flash', 1.65, 9.9],
    ['vertex-flash-2-5', 'google/gemini-2.5-flash', 0.3, 2.5],
    ['bedrock-kimi-k2-5', 'moonshotai.kimi-k2.5', 0.72, 3.6],
    ['bedrock-ministral-3b', 'mistral.ministral-3-3b-instruct', 0.12, 0.12],
    ['bedrock-qwen-32b', 'qwen.qwen3-32b-v1:0', 0.18, 0.71],
  ];
  const models = cases.map(([name, model]) => ({
    name,
    params: { model },
    provider: name.startsWith('vertex-') ? 'openai' : 'bedrock',
  }));
  const server = createServer(
    handler(
      false,
      async (url, init) => {
        if (url.endsWith('/completions'))
          return Response.json({ model: JSON.parse(init.body).model });
        if (url.endsWith('/runtime'))
          return Response.json({
            build: { version: 'test' },
            configReload: { synchronized: true },
          });
        if (url.endsWith('/ready')) return new Response('ok');
        return Response.json({ llm: { models, policies: { localRateLimit: [] } } });
      },
      undefined,
      async () => true,
    ),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const base = 'http://127.0.0.1:' + server.address().port;
  const overview = async () => (await (await fetch(base + '/console/api/overview')).json()).routes;
  for (const [name, model, input, output] of cases) {
    const response = await fetch(base + '/v1/chat/completions', {
      method: 'POST',
      headers: { authorization: 'Bearer synthetic', 'content-type': 'application/json' },
      body: JSON.stringify({
        model: name,
        max_tokens: 64,
        messages: [{ role: 'user', content: 'ok' }],
      }),
    });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).model, name);
    const row = (await overview()).find((r) => r.name === name);
    assert.equal(row.region, name.startsWith('vertex-') ? 'asia-south1' : 'ap-south-1');
    assert.deepEqual(row.usdPerMillion, { input, output });
  }
  models[0].params.model = 'unknown';
  assert.equal((await overview())[0].usdPerMillion, null);
});

test('only production Roamie can synthesize bounded speech using the two fixed voices', async (t) => {
  const calls = [],
    audit = [];
  const server = createServer(
    createHandler(
      false,
      async (url, options) => {
        calls.push({ url, options });
        return Response.json({ candidates: [] });
      },
      async () => 'fixture-provider',
      undefined,
      async (bearer) => (bearer === 'Bearer product' ? 'roamie-api-production' : 'probe'),
      (event) => audit.push(event),
    ),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const post = (body, authorization = 'Bearer product') =>
    fetch('http://127.0.0.1:' + server.address().port + '/v1/speech', {
      method: 'POST',
      headers: { authorization, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
  const input = { text: 'ଧନ୍ୟବାଦ', voice: 'Sulafat' };
  assert.equal((await post(input, '')).status, 401);
  assert.equal((await post(input, 'Bearer other')).status, 403);
  for (const variant of [
    { text: ' ' },
    { text: 'a'.repeat(1001) },
    { voice: 'other' },
    { model: 'arbitrary' },
    { text: 'Bearer synthetic-token-123456789' },
  ]) {
    assert.equal((await post({ ...input, ...variant })).status, 400);
  }
  assert.equal(calls.length, 0);
  for (const voice of ['Sulafat', 'Algieba']) {
    const response = await post({ ...input, voice });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { candidates: [] });
    const { url, options } = calls.at(-1);
    assert.equal(
      url,
      'https://aiplatform.googleapis.com/v1/projects/tesseracthub-480811/locations/global/publishers/google/models/gemini-3.8-flash-tts:generateContent',
    );
    assert.equal(options.headers.authorization, 'Bearer fixture-provider');
    assert.equal(options.redirect, 'error');
    const body = JSON.parse(options.body);
    assert.deepEqual(body.contents, [{ role: 'user', parts: [{ text: input.text }] }]);
    assert.equal(
      body.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName,
      voice,
    );
  }
  assert.equal(JSON.stringify(audit).includes(input.text), false);
});

test('structured Roamie chat records trace and priced usage without payload', async (t) => {
  const rows = [];
  let count = 0;
  const server = createServer(
    createHandler(
      false,
      async () =>
        ++count === 1
          ? new Response(null, { status: 503 })
          : Response.json({ choices: [], usage: { prompt_tokens: 25, completion_tokens: 5 } }),
      undefined,
      undefined,
      async () => 'roamie-api-production',
      (e) => rows.push(e),
    ),
  );
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const trace = '01914673-814c-7123-9c4d-84189569fcde';
  const res = await fetch('http://127.0.0.1:' + server.address().port + '/v1/chat/completions', {
    method: 'POST',
    headers: {
      authorization: 'Bearer fixture',
      'x-roamie-trace': trace,
      'content-type': 'application/json',
    },
    body: JSON.stringify({
      model: 'vertex-chat',
      messages: [{ role: 'user', content: 'sensitive words' }],
      temperature: 0,
      max_tokens: 128,
      response_format: {
        type: 'json_schema',
        json_schema: { name: 'test', schema: { type: 'object', properties: {} } },
      },
    }),
  });
  assert.equal(res.status, 200);
  await res.text();
  assert.equal(rows[0].status, 503);
  assert.equal(rows[0].traceId, trace);
  assert.equal(rows.at(-1).model, 'vertex-flash');
  assert.equal(rows.at(-1).traceId, trace);
  assert.equal(rows.at(-1).inputTokens, 25);
  assert.ok(rows.at(-1).estimatedUsd > 0);
  assert.doesNotMatch(JSON.stringify(rows), /fixture|sensitive words/);
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { proxyVertex, validateRequest, createFederatedAuth } from './vertex.mjs';

const config = { project: 'test-project', location: 'australia-southeast1', models: ['google/gemini-2.5-flash'], maxTokens: 4096, timeoutMs: 1000 };
const body = { model: config.models[0], messages: [{ role: 'user', content: 'synthetic hello' }], max_tokens: 16 };
const request = (value = body) => ({ requestContext: { http: { method: 'POST' } }, rawPath: '/v1/chat/completions', headers: { 'content-type': 'application/json' }, body: JSON.stringify(value) });

test('denies unknown model, missing output bound and oversized input before obtaining credentials', async () => {
  let tokens = 0;
  const deps = { token: async () => { tokens++; }, fetch: async () => assert.fail('must not send') };
  for (const invalid of [{ ...body, model: 'unapproved' }, { ...body, max_tokens: undefined }, { ...body, max_tokens: 4097 }, { ...body, messages: [] }]) {
    await assert.rejects(proxyVertex(request(invalid), config, deps), { status: 400 });
  }
  assert.throws(() => validateRequest(request({ ...body, extra: 'a'.repeat(1024 * 1024) }), config), { status: 413 });
  assert.equal(tokens, 0);
});

test('uses the fixed regional endpoint and replaces all caller credentials', async () => {
  const event = request(); event.headers.authorization = 'caller-secret';
  const response = await proxyVertex(event, config, {
    token: async () => 'short-lived-token',
    fetch: async (url, options) => {
      assert.equal(url, 'https://australia-southeast1-aiplatform.googleapis.com/v1beta1/projects/test-project/locations/australia-southeast1/endpoints/openapi/chat/completions');
      assert.deepEqual(options.headers, { authorization: 'Bearer short-lived-token', 'content-type': 'application/json' });
      assert.equal(JSON.parse(options.body).model, body.model);
      return new Response('{"choices":[]}', { headers: { 'content-type': 'application/json' } });
    },
  });
  assert.equal(response.status, 200);
});

test('returns generic provider errors without forwarding secret-bearing error bodies', async () => {
  await assert.rejects(proxyVertex(request(), config, {
    token: async () => 'token', fetch: async () => new Response('credential=do-not-disclose', { status: 403 }),
  }), error => error.status === 502 && !error.message.includes('do-not-disclose'));
});

test('credential failures are excluded from availability fallback and do not call the model', async () => {
  await assert.rejects(proxyVertex(request(), config, {
    token: async () => { throw new Error('invalid synthetic credential'); }, fetch: async () => assert.fail('credentials failed'),
  }), { status: 502 });
});

test('rejects unsupported paths and malformed encodings', () => {
  assert.throws(() => validateRequest({ ...request(), rawPath: '/admin' }, config), { status: 404 });
  assert.throws(() => validateRequest({ ...request(), body: '{' }, config), { status: 400 });
  assert.throws(() => validateRequest({ ...request(), requestContext: { http: { method: 'GET' } } }, config), { status: 405 });
});

test('passes an abort deadline and never retries a potentially billable request', async () => {
  let calls = 0;
  await assert.rejects(proxyVertex(request(), config, {
    token: async () => 'token', fetch: async (_url, options) => { calls++; assert.ok(options.signal); throw new Error('upstream disconnected'); },
  }), { status: 503 });
  assert.equal(calls, 1);
});

test('Google federation signs regional STS identities using renewable AWS session credentials', async () => {
  let calls = 0;
  const env = { AWS_REGION: 'ap-southeast-2', GCP_WIF_AUDIENCE: '//iam.googleapis.com/projects/123/locations/global/workloadIdentityPools/synthetic/providers/aws', GCP_SERVICE_ACCOUNT: 'synthetic@synthetic-project.iam.gserviceaccount.com' };
  const auth = createFederatedAuth(env, async () => { calls++; return { accessKeyId: `SYNTHETIC${calls}`, secretAccessKey: 'synthetic-only', sessionToken: `synthetic-session-${calls}` }; });
  const first = JSON.parse(decodeURIComponent(await auth.retrieveSubjectToken()));
  const second = JSON.parse(decodeURIComponent(await auth.retrieveSubjectToken()));
  assert.equal(first.url, 'https://sts.ap-southeast-2.amazonaws.com?Action=GetCallerIdentity&Version=2011-06-15');
  assert.ok(first.headers.some(h => h.key.toLowerCase() === 'x-goog-cloud-target-resource' && h.value === env.GCP_WIF_AUDIENCE));
  assert.ok(second.headers.some(h => h.key.toLowerCase() === 'x-amz-security-token' && h.value === 'synthetic-session-2'));
  assert.equal(calls, 2);
});

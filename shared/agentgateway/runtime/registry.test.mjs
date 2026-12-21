import assert from 'node:assert/strict';
import { test } from 'node:test';
import { registryHeaders } from './registry.mjs';

const origin = 'https://aregistry.tesserix.app';
const headers = {
  host: 'aregistry.tesserix.app',
  origin,
  'x-amzn-oidc-identity': 'verified-subject',
  'x-forwarded-user': 'spoof',
  'x-forwarded-groups': 'spoof',
  'x-agentic-registry-deploy-key': 'publisher',
  authorization: 'spoof',
  cookie: 'session',
};
const write = { method: 'POST', url: '/v0/skills', headers };

test('verified human edits as global admin without forwarding credentials', async () => {
  const result = await registryHeaders(write, async () => true);
  assert.equal(result['x-forwarded-user'], 'verified-subject');
  assert.equal(result['x-forwarded-groups'], 'registry:admin');
  for (const key of [
    'cookie',
    'authorization',
    'x-agentic-registry-deploy-key',
    'x-amzn-oidc-identity',
  ])
    assert.equal(result[key], undefined);
});
test('reject forged identities and cross-site editing', async () => {
  assert.equal(await registryHeaders(write, async () => false), null);
  for (const origin of [undefined, 'https://elsewhere.invalid'])
    assert.equal(
      await registryHeaders({ ...write, headers: { ...headers, origin } }, async () => true),
      null,
    );
});
test('publisher can only apply with machine key, never human privileges', async () => {
  const req = {
    method: 'POST',
    url: '/v0/apply',
    headers: { ...headers, host: 'publish-aregistry.tesserix.app:8443' },
  };
  const result = await registryHeaders(req, async () => true);
  assert.equal(result['x-agentic-registry-deploy-key'], 'publisher');
  assert.equal(result['x-forwarded-groups'], undefined);
  assert.equal(await registryHeaders({ ...req, url: '/v0/skills' }, async () => true), null);
});

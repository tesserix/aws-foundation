import { test } from 'node:test';
import assert from 'node:assert/strict';
import { additions } from './catalog.mjs';
test('only add missing routes, preserve admin edits and custom rates', () => {
  const original = {
    custom: {
      providers: { bedrock: { models: { 'openai.gpt-oss-20b-1:0': { rates: { input: '1' } } } } },
    },
  };
  const first = additions([{ id: 'bedrock-chat' }, { id: 'vertex-chat' }], original);
  assert.equal(first.models.length, 11);
  assert.equal(
    first.catalog.custom.providers.bedrock.models['openai.gpt-oss-20b-1:0'].rates.input,
    '1',
  );
  assert.equal(
    first.catalog.custom.providers.openai.models['google/gemini-3.5-flash'].rates.output,
    '9.9',
  );
  assert.equal(
    first.models.find((x) => x.name === 'bedrock-kimi-k2-5').params.awsRegion,
    'ap-south-1',
  );
  assert.equal(
    first.models.find((x) => x.name === 'vertex-flash').params.baseUrl,
    'http://127.0.0.1:8081/v1',
  );
  const second = additions(
    first.models
      .map(({ name }) => ({ id: name }))
      .concat([{ id: 'bedrock-chat' }, { id: 'vertex-chat' }]),
    first.catalog,
  );
  assert.deepEqual(second, { models: [], catalog: null });
});

test('India failover profiles are internal and do not grant general access', async () => {
  const {aliases, bedrockModels, cameraProfiles} = await import('./models.mjs');
  const {models} = additions([]);
  for (const [name, profile] of Object.entries(cameraProfiles)) {
    assert.ok(!aliases.includes(name));
    assert.ok(!bedrockModels.includes(profile));
    assert.ok(profile.startsWith('in.'));
    const row = models.find(m => m.name === name);
    assert.equal(row.params.awsRegion,'ap-south-1');
    assert.equal(row.params.model,profile);
  }
});

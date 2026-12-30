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
  assert.equal(first.models.length, 15);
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

test('camera bootstrap only adds missing internal routes and verifies persistence', async () => {
  const { ensureCameraRoutes } = await import('./catalog.mjs');
  const rows = [{id:'unrelated',value:{provider:'custom'}}];
  let writes = 0;
  const store = async (kind, values) => {
    assert.equal(kind, 'llm.model');
    if (values) {
      writes++;
      rows.push(...values.map(value => ({id:value.name,value,source:'database'})));
    }
    return rows;
  };
  await ensureCameraRoutes(store);
  assert.deepEqual(rows.slice(1).map(r => r.id).sort(),
    ['bedrock-gpt-oss-120b','mothersden-claude','mothersden-openai','pawsense-india-claude','pawsense-india-sonnet-56','roamie-india-claude','roamie-india-openai','vertex-flash']);
  assert.equal(rows.find(r=>r.id==='pawsense-india-sonnet-56').value.params.model, 'in.anthropic.claude-sonnet-5-6');
  assert.equal(rows.find(r=>r.id==='roamie-india-claude').value.params.model, 'in.anthropic.claude-haiku-5-5');
  await ensureCameraRoutes(store);
  assert.equal(writes,1);
  rows[1].value.provider='unexpected';
  await assert.rejects(ensureCameraRoutes(store), /conflict/);
  assert.equal(writes,1);
  await assert.rejects(ensureCameraRoutes(async () => []), /persist/);
});

// Run beside an isolated hybrid gateway with its admin listener on loopback.
import { pathToFileURL } from 'node:url';
import routes from './models.json' with { type: 'json' };

import { cameraProfiles, marketingProfiles } from './models.mjs';

export function additions(existing, current = {}) {
  const models = [];
  const catalog = structuredClone(current);
  catalog.custom ??= {};
  catalog.custom.providers ??= {};
  let changed = false;
  for (const [name, { model, region, input, output }] of Object.entries(routes)) {
    const aws = region === 'ap-south-1';
    const provider = aws ? 'bedrock' : 'openai';
    if (!existing.some((row) => row.id === name)) {
      models.push(
        aws
          ? { name, provider, params: { model, awsRegion: region }, auth: { aws: {} } }
          : { name, provider, params: { model, baseUrl: 'http://127.0.0.1:8081/v1' } },
      );
    }
    const group = (catalog.custom.providers[provider] ??= { models: {} });
    if (!group.models[model]) {
      group.models[model] = { rates: { input: String(input), output: String(output) } };
      changed = true;
    }
  }
  // No invented prices. Leave provider-specific rates to the reviewed billing catalog.
  for (const [name, model] of Object.entries({...cameraProfiles, ...marketingProfiles})) {
    const row = existing.find(item => item.id === name);
    if (row?.value && (row.value.params?.model !== model || row.value.params.awsRegion !== 'ap-south-1'))
      throw Error('Unexpected India camera profile');
    if (!row) models.push({name,provider:'bedrock',params:{model,awsRegion:'ap-south-1'},auth:{aws:{}}});
  }
  return { models, catalog: changed ? catalog : null };
}

async function resources(kind, values) {
  const endpoint = 'http://127.0.0.1:15000/api/config/resources/' + kind;
  const r = await fetch(endpoint, {
    redirect: 'error',
    signal: AbortSignal.timeout(30000),
    ...(values
      ? {
          method: 'PUT',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ resources: values.map((value) => ({ value })) }),
        }
      : {}),
  });
  if (!r.ok) throw Error(kind + ' HTTP ' + r.status);
  return (await r.json()).resources;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const existing = await resources('llm.model');
  const current = (await resources('modelCatalog'))[0]?.value;
  const { models, catalog } = additions(existing, current);
  console.log(
    'Missing aliases',
    models.map((m) => m.name),
    'Add rates',
    Boolean(catalog),
  );
  if (process.argv[2] === '--apply') {
    if (models.length) await resources('llm.model', models);
    if (catalog) await resources('modelCatalog', [catalog]);
    const after = await resources('llm.model');
    const prices = (await resources('modelCatalog'))[0]?.value;
    const pending = additions(after, prices);
    if (pending.models.length || pending.catalog) throw Error('Catalog verification failed');
    for (const [name, route] of Object.entries(routes)) {
      const row = after.find((r) => r.id === name);
      if (row.source !== 'database' || row.value.params.model !== route.model)
        throw Error('Review existing route ' + name);
    }
    console.log('Verified models and rate entries', Object.keys(routes).length);
  }
}

// Only populate the internal camera dependencies through the private Solo listener.
// Never change unrelated routes, existing bindings, credentials or pricing.
export async function ensureCameraRoutes(store = resources) {
  const expected = additions([]).models.filter(m =>
    m.name === 'vertex-flash' || m.name === 'bedrock-gpt-oss-120b' || Object.hasOwn(cameraProfiles, m.name) || Object.hasOwn(marketingProfiles, m.name));
  async function missing() {
    const rows = await store('llm.model');
    if (!Array.isArray(rows)) throw Error('Missing gateway catalog');
    return expected.filter(model => {
      const row = rows.find(r => r.id === model.name);
      if (!row) return true;
      if (row.value?.provider !== model.provider ||
          Object.entries(model.params).some(([k,v]) => row.value.params?.[k] !== v))
        throw Error('Camera route conflict');
      return false;
    });
  }
  const pending = await missing();
  if (pending.length) {
    await store('llm.model', pending);
    if ((await missing()).length) throw Error('Camera routes did not persist');
  }
  return expected.length;
}

export async function startCameraRoutes() {
  for (const delay of [1000, 3000, 10000, 30000, 60000]) {
    await new Promise(resolve => setTimeout(resolve, delay));
    try {
      const count = await ensureCameraRoutes();
      console.log(JSON.stringify({operation:'camera-routes',status:'ready',count}));
      return;
    } catch (error) {
      const conflict = error.message === 'Camera route conflict';
      console.warn(JSON.stringify({operation:'camera-routes',status:conflict ? 'conflict' : 'unavailable'}));
      if (conflict) return;
    }
  }
}

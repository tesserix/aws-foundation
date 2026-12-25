// Public model metadata only. These rows never enter the routing configuration.
const maxRows = 50000;
export const interval = 6 * 60 * 60 * 1000;

async function pages(fetchPage, key) {
  const rows = [];
  const seen = new Set();
  let token;
  do {
    const page = await fetchPage(token, seen.size + 1);
    if (!Array.isArray(page[key])) throw Error('Invalid catalog response');
    rows.push(...page[key]);
    token = page.nextPageToken ?? page.nextToken;
    if (seen.has(token) || seen.size >= 250 || rows.length > maxRows) throw Error('Invalid pagination');
    seen.add(token);
  } while (token);
  return rows;
}

const actions = {
  requestAccess:'Request access', deploy:'Deploy', deployGke:'Deploy to GKE',
  multiDeployVertex:'Deploy', openNotebook:'Notebook', openNotebooks:'Notebook',
  openGenerationAiStudio:'Studio', openFineTuningPipeline:'Fine tuning',
  openFineTuningPipelines:'Fine tuning', openPromptTuningPipeline:'Prompt tuning',
  openEvaluationPipeline:'Evaluation', viewRestApi:'REST API', openGenie:'Genie',
  createApplication:'Create application',
};

export async function discoverVertex(get, pause = ms => new Promise(resolve => setTimeout(resolve, ms))) {
  // Only public publisher metadata goes to Model Garden. Inference stays on its existing routes.
  const list = region => pages(async (token, page) => {
    const url = new URL('https://' + region + '-aiplatform.googleapis.com/v1beta1/publishers/*/models');
    url.searchParams.set('view','PUBLISHER_MODEL_VIEW_BASIC');
    url.searchParams.set('pageSize','300');
    url.searchParams.set('fields','nextPageToken,publisherModels(name,launchStage,supportedActions)');
    if (token) url.searchParams.set('pageToken',token);
    for (let attempt = 0; ; attempt++) {
      try {
        const result = await get(url);
        // Retain action labels only, not the provider's deployment templates and links.
        return {
          nextPageToken: result.nextPageToken,
          publisherModels: result.publisherModels.map(({name,launchStage,supportedActions}) => ({
            name,launchStage,labels:Object.keys(actions).filter(key => supportedActions?.[key]),
          })),
        };
      } catch (error) {
        const retry = error.status === 429 || error.status >= 500 ||
          error.name === 'TimeoutError' || (error instanceof TypeError && error.cause);
        if (!retry || attempt >= 3) {
          console.warn(JSON.stringify({operation:'publisher-page-failed',region,page,status:error.status ?? null}));
          throw error;
        }
        await pause(2000 * 2 ** attempt + Math.random() * 1000);
      }
    }
  }, 'publisherModels');
  const models = (await Promise.all(['us-central1','asia-south1'].map(list))).flat();
  const grouped = new Map();
  for (const model of models) {
    const match = /^publishers\/([^/]+)\/models\/([^/@]+)(?:@[^/]+)?$/.exec(model.name);
    if (!match) throw Error('Invalid publisher model');
    const [,publisher,id] = match;
    const key = publisher + '/' + id;
    const row = grouped.get(key) ?? {id,publisher,stage:model.launchStage || 'Unspecified',actions:[]};
    for (const action of model.labels) {
      if (!row.actions.includes(actions[action])) row.actions.push(actions[action]);
    }
    row.status = row.actions.includes('Request access') ? 'Request access option'
      : row.actions.includes('Deploy') ? 'Deployment option' : 'Catalog only';
    grouped.set(key,row);
  }
  return [...grouped.values()];
}

export async function discoverBedrock(get) {
  const {modelSummaries} = await get('/foundation-models',{});
  if (!modelSummaries?.length) throw Error('Empty Bedrock catalog');
  const profiles = await pages(nextToken => get('/inference-profiles', {
    type:'SYSTEM_DEFINED', ...(nextToken ? {nextToken} : {}),
  }), 'inferenceProfileSummaries');
  const rows = new Map();
  for (const model of modelSummaries) {
    const id = model.modelId;
    rows.set(id,{id,publisher:model.providerName,stage:model.modelLifecycle?.status ?? 'Unspecified',
      status:model.inferenceTypesSupported?.includes('ON_DEMAND') ? 'Mumbai on demand' : 'Verify region',
      actions:model.inputModalities ?? []});
  }
  for (const profile of profiles) {
    if (profile.status !== 'ACTIVE' || !profile.inferenceProfileId.startsWith('in.')) continue;
    const id = profile.inferenceProfileId.slice(3);
    if (!rows.has(id)) rows.set(id,{id,publisher:id.split('.')[0],stage:'ACTIVE',actions:[]});
    const row = rows.get(id);
    if (row.status !== 'Mumbai on demand') row.status = 'India profile';
  }
  return [...rows.values()];
}

function validate(rows) {
  if (!Array.isArray(rows) || !rows.length || rows.length > maxRows) throw Error('Invalid catalog size');
  return rows.map(({id,publisher,status,stage,actions}) => {
    if (!Array.isArray(actions) || actions.length > 50 ||
        ![id,publisher,status,stage,...actions].every(s => typeof s === 'string' &&
          s.length > 0 && s.length <= 256 && !/arn:aws|https?:|@|[0-9]{12}|[\x00-\x1f]/.test(s)))
      throw Error('Unexpected catalog metadata');
    return {id,publisher,status,stage,actions};
  });
}

export async function refresh(store, discover, now = Date.now(), seed = [], key = row => row.publisher + '/' + row.id) {
  const {snapshot,etag} = await store.read();
  const previous = snapshot && {updated:snapshot.updated,rows:validate(snapshot.rows)};
  if (previous && Number.isSafeInteger(previous.updated) && previous.updated <= now &&
      now - previous.updated < interval) return previous;
  try {
    const rows = validate(await discover());
    const listed = new Set(rows.map(key));
    for (const row of previous?.rows ?? seed) {
      if (!listed.has(key(row))) rows.push({...row,status:'Not in latest listing',actions:[]});
    }
    const next = {updated:now,rows:validate(rows)};
    await store.write(next,etag);
    return next;
  } catch (error) {
    if (!previous) throw error;
    return {...previous,stale:true};
  }
}

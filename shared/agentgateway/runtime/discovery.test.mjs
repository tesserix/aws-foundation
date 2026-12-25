import { test } from 'node:test';
import assert from 'node:assert/strict';
import { discoverVertex, discoverBedrock, refresh, interval } from './discovery.mjs';

test('Vertex follows every page, groups versions by publisher and drops private metadata', async () => {
  const pages = [
    {publisherModels:[{name:'publishers/google/models/test@001', supportedActions:{requestAccess:{url:'private'}}}],nextPageToken:'a+b'},
    {publisherModels:[{name:'publishers/google/models/test@002',supportedActions:{deploy:{}}},{name:'publishers/other/models/test'}]},
  ];
  const rows = await discoverVertex(async url => {
    if (url.hostname.startsWith('asia-south1-')) return {publisherModels:[]};
    if (pages.length === 1) assert.equal(url.searchParams.get('pageToken'), 'a+b');
    return pages.shift();
  });
  assert.equal(rows.length, 2);
  assert.deepEqual(rows[0].actions.sort(), ['Deploy','Request access']);
  assert.doesNotMatch(JSON.stringify(rows), /private/);
  await assert.rejects(discoverVertex(async () => ({publisherModels:[],nextPageToken:'loop'})));
});

test('Bedrock resolves India profiles on later pages without claiming global routes', async () => {
  const rows = await discoverBedrock(async (path, query) => {
    if (path === '/foundation-models') return {modelSummaries:[
      {modelId:'x.chat',providerName:'X',inferenceTypesSupported:['ON_DEMAND'],inputModalities:['TEXT']},
    ]};
    return query.nextToken
      ? {inferenceProfileSummaries:[{inferenceProfileId:'in.y.z',status:'ACTIVE'}]}
      : {inferenceProfileSummaries:[{inferenceProfileId:'global.x.chat',status:'ACTIVE'}],nextToken:'2'};
  });
  assert.deepEqual(rows.map(row => [row.id,row.status]), [['x.chat','Mumbai on demand'],['y.z','India profile']]);
});

test('restart restores each persisted snapshot and failed or empty refresh keeps the previous timestamp', async () => {
  const row = {id:'test',publisher:'vendor',actions:[],status:'Catalog only',stage:'GA'};
  let stored;
  const store = {
    read: async () => ({snapshot:stored, etag:stored && 'old'}),
    write: async (data, etag) => {
      assert.equal(etag, stored && 'old');
      stored = data;
    },
  };
  const now = Date.now();
  await refresh(store, async () => [row], now);
  assert.equal((await refresh(store, assert.fail, now+1)).updated, now);
  for (const fail of [async () => [], async () => { throw Error('timeout'); }]) {
    const result = await refresh(store, fail, now+interval);
    assert.equal(result.updated, now);
    assert.deepEqual(result.rows,[row]);
    assert.equal(result.stale,true);
  }
  const next = await refresh(store, async () => [{...row,id:'new'}], now+interval);
  assert.equal(next.rows[0].id,'new');
  assert.equal(stored.updated,now+interval);
});

test('a regional response does not silently discard previously visible models', async () => {
  const old = {id:'old',publisher:'X',stage:'GA',status:'Mumbai on demand',actions:['TEXT']};
  const snapshot = {rows:[old],updated:1};
  let saved;
  const result = await refresh({
    read:async () => ({snapshot,etag:'first'}),
    write:async value => { saved = value; },
  }, async () => [{...old,id:'new'}], interval+1);
  assert.deepEqual(result.rows.map(row => row.id),['new','old']);
  assert.equal(saved.rows[1].status,'Not in latest listing');
  assert.deepEqual(saved.rows[1].actions,[]);
});

test('a concurrent snapshot winner is never overwritten with an unconditional retry', async () => {
  const row = {id:'first',publisher:'X',stage:'GA',status:'Catalog only',actions:[]};
  let attempts = 0;
  const result = await refresh({
    read:async () => ({snapshot:{rows:[row],updated:1},etag:'first'}),
    write:async (_,etag) => { attempts++; assert.equal(etag,'first'); throw Error('412'); },
  },async () => [{...row,id:'second'}],interval+1);
  assert.equal(attempts,1);
  assert.equal(result.stale,true);
  assert.equal(result.rows[0].id,'first');
});

test('Model Garden uses the publisher wildcard and combines the catalog with Mumbai metadata', async () => {
  const hosts = [];
  const rows = await discoverVertex(async url => {
    assert.equal(url.pathname,'/v1beta1/publishers/*/models');
    hosts.push(url.hostname);
    const id = url.hostname.startsWith('asia-south1-') ? 'regional' : 'garden';
    return {publisherModels:[{name:'publishers/google/models/' + id},{name:'publishers/example/models/shared'}]};
  });
  assert.deepEqual(hosts.sort(),['asia-south1-aiplatform.googleapis.com','us-central1-aiplatform.googleapis.com']);
  assert.deepEqual(rows.map(row=>row.id).sort(),['garden','regional','shared']);
});

test('large Model Garden listings survive throttling and retain the last page', async () => {
  let throttled = false;
  const rows = await discoverVertex(async url => {
    if (url.hostname.startsWith('asia-south1-')) return {publisherModels:[]};
    const page = Number(url.searchParams.get('pageToken'));
    if (page === 2 && !throttled) {
      throttled = true;
      throw Object.assign(Error('quota'), {status:429});
    }
    return {
      publisherModels:Array.from({length:300}, (_,i) => ({name:'publishers/hf-example/models/model-' + (page*300+i)})),
      nextPageToken:page < 34 ? String(page+1) : undefined,
    };
  },async () => {});
  assert.equal(rows.length,10500);
  assert.equal(rows.at(-1).id,'model-10499');
  assert.equal(throttled,true);
});

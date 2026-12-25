import { test } from 'node:test';
import assert from 'node:assert/strict';
import { discoverVertex, discoverBedrock, validate } from './discovery.mjs';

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

test('manual requests return only display metadata and reject invalid listings', () => {
  const row = {id:'test',publisher:'vendor',actions:[],status:'Catalog only',stage:'GA'};
  assert.deepEqual(validate([{...row,privateUrl:'https://example.com'}]),[row]);
  assert.throws(() => validate([]));
  assert.throws(() => validate([{...row,publisher:'arn:aws:private'}]));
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

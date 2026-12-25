import test from 'node:test';
import assert from 'node:assert/strict';
import { summarizeUsage, usageRequest } from './console/usage.mjs';

test('request uses a bounded UTC window with model and provider groups', () => {
  const query = usageRequest(24, Date.parse('2026-12-25T01:00:00Z'));
  assert.equal(query.timeRange.from,'2026-12-24T01:00:00.000Z');
  assert.deepEqual(query.groupBy.map(g => g.field), ['provider','requestModel','responseModel']);
});

test('combine retained Solo usage without treating missing prices as free', () => {
  const base = {requests:2,inputTokens:1000,outputTokens:100,errors:1};
  const result = summarizeUsage([
    {...base,group:{provider:'openai',requestModel:'vertex-chat',responseModel:'google/gemini'},cost:0.25},
    {...base,group:{provider:'bedrock',requestModel:'other'},cost:null},
    {...base,group:{provider:'bedrock',requestModel:'trial'},cost:0},
  ],[{name:'vertex-chat',region:'asia-south1'}]);
  assert.equal(result.requests,6);
  assert.equal(result.inputTokens,3000);
  assert.equal(result.outputTokens,300);
  assert.equal(result.errors,3);
  assert.equal(result.cost,0.25);
  assert.equal(result.unpriced,2);
  assert.equal(result.rows[0].provider,'Google Vertex AI');
  assert.equal(result.rows[1].provider,'Amazon Bedrock');
  assert.equal(result.rows[1].cost,null);
  assert.equal(summarizeUsage([{...base,group:{}}],[]).cost,null);
});

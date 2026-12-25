import { test } from 'node:test';
import assert from 'node:assert/strict';
import aws from './console/bedrock.json' with { type: 'json' };
import google from './console/vertex.json' with { type: 'json' };

test('inventory covers regional restrictions and access actions without private metadata', () => {
  assert.ok(aws.length === 89 && google.length === 298);
  assert.ok(google.some(row => row.actions.includes('Request access')));
  assert.ok(google.some(row => row.actions.includes('Deploy')));
  assert.equal(aws.find(row => row.id === 'openai.gpt-6.3-astra').status, 'Outside India');
  assert.equal(aws.find(row => row.id === 'anthropic.claude-sonnet-5-6').status, 'India profile');
  for (const row of [...aws,...google]) {
    assert.deepEqual(Object.keys(row).sort(), ['actions','id','publisher','stage','status']);
    assert.doesNotMatch(JSON.stringify(row), /arn:aws|https?:|@|[0-9]{12}/);
  }
});

test('task suggestions refer to real catalog rows and separate translation from medical work', async () => {
  const {default: tasks} = await import('./console/tasks.json', {with:{type:'json'}});
  const ids = new Set([...google,...aws].map(row => row.id));
  assert.equal(Object.keys(tasks).length,20);
  for (const list of Object.values(tasks)) {
    assert.ok(list.length > 0);
    for (const id of list) assert.ok(ids.has(id),id);
  }
  assert.ok(tasks.Translation.includes('translate-llm'));
  assert.ok(tasks.Radiology.includes('cxr-foundation'));
  assert.ok(tasks.Pathology.includes('path-foundation'));
  assert.ok(!tasks.Translation.includes('medgemma'));
});

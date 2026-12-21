import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('public foundation runs Roamie shutdown without the product repo or credentials from it', () => {
  const workflow = readFileSync(new URL('../../../../.github/workflows/roamie-dev-sleep.yml', import.meta.url), 'utf8');
  assert.match(workflow, /cron: '0,30 23 \* \* \*'\s+timezone: Australia\/Melbourne/);
  assert.match(workflow, /github\.repository_id == '1487723365'/);
  assert.match(workflow, /github\.ref == 'refs\/heads\/main'/);
  assert.match(workflow, /github\.event_name == 'schedule' && 'stop' \|\| inputs.action/);
  assert.match(workflow, /role\/github-development-runtime-roamie/);
  assert.doesNotMatch(workflow, /repository:|secrets\.|pull_request_target|^    environment:/m);
  assert.match(workflow, /node shared\/development\/runtime-control\/roamie\/dev-runtime.mjs/);
});

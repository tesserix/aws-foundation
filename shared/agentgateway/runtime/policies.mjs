// Run in the local network namespace of a hybrid gateway, during a quiet edit window.
import policies from './policies.json' with { type: 'json' };
const endpoint = 'http://127.0.0.1:15000/api/config/resources/llm.policy';
async function resources(entries) {
  const result = await fetch(entries ? endpoint + '/' + entries.id : endpoint, {
    signal: AbortSignal.timeout(15000),
    redirect: 'error',
    ...(entries
      ? {
          method: 'PUT',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ value: entries.value }),
        }
      : {}),
  });
  if (!result.ok) throw Error('Native policy API returned ' + result.status);
  return (await result.json()).resources;
}
const existing = await resources();
const missing = Object.entries(policies)
  .filter(([id]) => !existing.some((r) => r.id === id))
  .map(([id, value]) => ({ id, value }));
console.log(
  'Missing policies',
  missing.map((entry) => entry.id),
);
if (process.argv[2] === '--apply') {
  for (const item of missing) await resources(item);
  const after = await resources();
  for (const id of Object.keys(policies)) {
    if (!after.some((r) => r.id === id && r.source === 'database'))
      throw Error('Check native ownership for ' + id);
  }
  console.log('Verified native policies, created', missing.length);
}

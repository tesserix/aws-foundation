import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const script = fileURLToPath(new URL('../snapshot-provenance.sh', import.meta.url));
const id = 'development-shared-seed-test';
const snapshot = { id: 'db-INTIDZYQMZQ65HSYHGPVRMOYII', arn: `arn:aws:rds:ap-south-1:737498657979:snapshot:${id}`, source: 'development-dbinstance', status: 'available', encrypted: true, engine: 'postgres', port: 5432, vpc: 'vpc-00fc458c02b82ce74' };

function verify(data, account = '737498657979', input = { snapshot_id: id }) {
  const dir = mkdtempSync(join(tmpdir(), 'parallel-provenance-test-'));
  try {
    writeFileSync(join(dir, 'snapshot.json'), JSON.stringify(data));
    writeFileSync(join(dir, 'aws'), `#!/usr/bin/env bash
if [[ "$1 $2" == "sts get-caller-identity" ]]; then printf '%s' "$TEST_ACCOUNT"
elif [[ "$1 $2" == "rds describe-db-snapshots" ]]; then cat "$TEST_SNAPSHOT"
else exit 1
fi
`);
    chmodSync(join(dir, 'aws'), 0o700);
    return spawnSync('bash', [script], { input: JSON.stringify(input), encoding: 'utf8', timeout: 5000,
      env: { ...process.env, PATH: `${dir}:${process.env.PATH}`, TEST_ACCOUNT: account, TEST_SNAPSHOT: join(dir, 'snapshot.json') } });
  } finally { rmSync(dir, { recursive: true, force: true }); }
}

test('verifies immutable snapshot provenance without querying the retired source instance', () => {
  const result = verify([snapshot]);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), { verified: 'true' });
});

test('refuses a recreated source, foreign account, unready or unencrypted snapshot', () => {
  for (const changes of [{ id: 'db-recreated' }, { arn: snapshot.arn.replace('737498657979', '838547582458') }, { status: 'creating' }, { encrypted: false }, { port: 1234 }]) {
    const result = verify([{ ...snapshot, ...changes }]);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Cannot verify immutable development snapshot provenance/);
    assert.doesNotMatch(result.stdout + result.stderr, /db-recreated|838547582458/);
  }
  assert.notEqual(verify([snapshot], '838547582458').status, 0);
  assert.notEqual(verify([]).status, 0);
  assert.notEqual(verify([snapshot, snapshot]).status, 0);
  assert.notEqual(verify([snapshot], '737498657979', { snapshot_id: 'foreign;command' }).status, 0);
});

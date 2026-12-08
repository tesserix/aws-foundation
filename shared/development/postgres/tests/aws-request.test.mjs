import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const script = fileURLToPath(new URL('../rename-connection.mjs', import.meta.url));

test('CLI uses a private seekable JSON request file and removes it on downstream failure', () => {
  const fixture = mkdtempSync(join(tmpdir(), 'roamie-aws-cli-test-'));
  try {
    const receipt = join(fixture, 'receipt.json');
    const fake = join(fixture, 'aws');
    writeFileSync(fake, `#!${process.execPath}
const fs = require('node:fs');
const arg = process.argv[process.argv.indexOf('--cli-input-json') + 1];
const path = arg.slice('file://'.length);
const stat = fs.statSync(path);
if (!stat.isFile()) throw new Error('AWS requires a seekable request file');
const request = JSON.parse(fs.readFileSync(path, 'utf8'));
fs.writeFileSync(process.env.AWS_REQUEST_RECEIPT, JSON.stringify({path, mode:stat.mode & 0o777, request}));
console.log(JSON.stringify({Account:'unapproved-account'}));
`);
    chmodSync(fake, 0o700);
    const result = spawnSync(process.execPath, [script, '--check'], {
      env: { ...process.env, PATH: `${fixture}:${process.env.PATH}`, AWS_REQUEST_RECEIPT: receipt },
      encoding: 'utf8', timeout: 5000,
    });
    assert.equal(result.status, 1);
    assert.equal(existsSync(receipt), true, 'AWS must receive parseable JSON in a regular file');
    const captured = JSON.parse(readFileSync(receipt, 'utf8'));
    assert.deepEqual(captured.request, {});
    assert.equal(captured.mode, 0o600);
    assert.equal(existsSync(captured.path), false);
    assert.equal(existsSync(dirname(captured.path)), false);
    assert.match(result.stderr, /Private values were not published/);
  } finally {
    rmSync(fixture, { recursive: true, force: true });
  }
});

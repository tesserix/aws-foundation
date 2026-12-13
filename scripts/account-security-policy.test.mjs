import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync, readdirSync} from 'node:fs';

const root = new URL('../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');

test('the shared free module cannot provision paid services or hidden child modules', () => {
  const directory = new URL('modules/free-account-security/', root);
  const source = readdirSync(directory).filter(name => name.endsWith('.tf')).map(name => readFileSync(new URL(name, directory), 'utf8')).join('\n');
  assert.deepEqual([...source.matchAll(/\bresource\s+"([^"]+)"/g)].map(match => match[1]).sort(), ['aws_accessanalyzer_analyzer', 'aws_s3_account_public_access_block']);
  assert.doesNotMatch(source, /\b(module|provisioner|data)\s+"/);
});

test('every member account uses the same free policy, retaining only disabled legacy monitoring in development', () => {
  for (const stage of ['production', 'platform']) {
    const source = read(`security/${stage}/main.tf`);
    assert.match(source, /source\s*=\s*"\.\.\/\.\.\/modules\/free-account-security"/);
    assert.doesNotMatch(source, /\bresource\s+"|alert_recipients|modules\/account-security"/);
  }
  assert.match(read('security/development/main.tf'), /source\s*=\s*"\.\.\/\.\.\/modules\/account-security"/);
  assert.match(read('modules/account-security/main.tf'), /source\s*=\s*"\.\.\/free-account-security"/);
  assert.doesNotMatch(read('modules/account-security/main.tf'), /resource\s+"aws_(s3_account_public_access_block|accessanalyzer_analyzer)"/);
  for (const stage of ['development', 'production', 'platform']) assert.doesNotMatch(read(`security/${stage}/main.tf`), /enable_metered_monitoring\s*=\s*true/);
});

test('security account allowlists match the owning organization account inventory', () => {
  const organization = read('accounts/main.tf');
  for (const [stage, key] of [['development', 'development'], ['production', 'prod'], ['platform', 'platform']]) {
    const account = new RegExp(`\\b${key}\\s*=\\s*"(\\d{12})"`).exec(organization)?.[1];
    assert.ok(account, stage);
    assert.ok(read(`security/${stage}/main.tf`).includes(`allowed_account_ids = ["${account}"]`), stage);
  }
});

test('provider locks include multiple authenticated platform package hashes for macOS development and Linux CI', () => {
  for (const stack of ['modules/account-security', 'modules/free-account-security', 'security/development', 'security/production', 'security/platform']) {
    const lock = read(`${stack}/.terraform.lock.hcl`);
    const providers = [...lock.matchAll(/provider\s+"([^"]+)"\s*\{([\s\S]*?)\n\}/g)];
    assert.ok(providers.length > 0, stack);
    for (const [, provider, body] of providers) assert.ok((body.match(/"h1:/g) ?? []).length >= 2, `${stack}: ${provider} lacks an additional platform's package hash`);
  }
});

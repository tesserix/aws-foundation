import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export function renameConnection(value, oldHost, newHost) {
  let uri;
  try { uri = new URL(value); } catch { throw new Error('Invalid database connection'); }
  if (!['postgres:', 'postgresql:'].includes(uri.protocol) || !uri.username || !uri.password
    || ![oldHost, newHost].includes(uri.hostname) || (uri.port && uri.port !== '5432')
    || uri.searchParams.getAll('sslmode').length !== 1
    || !['require', 'verify-ca', 'verify-full'].includes(uri.searchParams.get('sslmode'))
    || uri.hash || !uri.pathname || uri.pathname === '/') {
    throw new Error('Invalid database connection');
  }
  if (uri.hostname === newHost) return value;
  const authority = value.indexOf('://') + 3;
  const end = value.indexOf('/', authority);
  const host = value.lastIndexOf('@', end) + 1;
  if (end < 0 || host < authority || value.slice(host, host + oldHost.length) !== oldHost) {
    throw new Error('Invalid database connection');
  }
  return value.slice(0, host) + newHost + value.slice(host + oldHost.length);
}

function aws(service, operation, request = {}) {
  const directory = mkdtempSync(join(tmpdir(), 'shared-rds-request-'));
  try {
    const path = join(directory, 'request.json');
    writeFileSync(path, JSON.stringify(request), { mode: 0o600 });
    const result = execFileSync('aws', [service, operation, '--profile', 'tesserix-development',
      '--region', 'ap-south-1', '--cli-connect-timeout', '10', '--cli-read-timeout', '30',
      '--cli-input-json', `file://${path}`, '--output', 'json', '--no-cli-pager'], {
      encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 1024 * 1024,
    });
    return JSON.parse(result);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

function main() {
  const mode = process.argv[2] ?? '--check';
  if (!['--check', '--apply'].includes(mode) || process.argv.length > 3) throw new Error('Invalid mode');
  if (aws('sts', 'get-caller-identity').Account !== '737498657979') throw new Error('Wrong account');
  const instances = aws('rds', 'describe-db-instances', {
    Filters: [{ Name: 'dbi-resource-id', Values: ['db-INTIDZYQMZQ65HSYHGPVRMOYII'] }],
  }).DBInstances;
  if (instances.length !== 1) throw new Error('Missing shared instance');
  const db = instances[0];
  const host = db.Endpoint?.Address;
  if (db.DBInstanceIdentifier !== 'development-dbinstance' || db.DBInstanceStatus !== 'available'
    || db.PubliclyAccessible || !db.StorageEncrypted || db.Endpoint.Port !== 5432
    || !/^development-dbinstance\.[a-z0-9]+\.ap-south-1\.rds\.amazonaws\.com$/.test(host ?? '')) {
    throw new Error('Renamed private encrypted shared instance is not ready');
  }
  const oldHost = host.replace(/^development-dbinstance\./, 'mark8ly-development-dbinstance-ddaaokfm.');
  const names = [
    '/mark8ly/development/db/marketplace-migrator-url',
    '/mark8ly/development/marketplace-api/database-url',
    '/mark8ly/development/openfga/datastore-uri',
  ];
  const response = aws('ssm', 'get-parameters', { Names: names, WithDecryption: true });
  const metadata = aws('ssm', 'describe-parameters', {
    ParameterFilters: [{ Key: 'Name', Option: 'Equals', Values: names }],
  }).Parameters;
  if (response.InvalidParameters?.length || response.Parameters.length !== names.length
    || metadata.length !== names.length) throw new Error('Missing connection parameters');
  const changes = names.map(name => {
    const parameter = response.Parameters.find(p => p.Name === name);
    const meta = metadata.find(p => p.Name === name);
    if (parameter?.Type !== 'SecureString' || meta?.Type !== 'SecureString' || !meta.KeyId
      || (meta.Policies?.length ?? 0) !== 0) throw new Error('Unsafe connection parameter metadata');
    const value = renameConnection(parameter.Value, oldHost, host);
    const uri = new URL(value);
    if ((name.endsWith('openfga/datastore-uri') && uri.pathname !== '/openfga')
      || (!name.endsWith('openfga/datastore-uri') && uri.pathname !== '/mark8ly_marketplace_api')) {
      throw new Error('Unexpected product database');
    }
    return { parameter, meta, value };
  });
  for (const { parameter, meta, value } of changes) {
    if (value === parameter.Value) {
      console.log(JSON.stringify({ name: parameter.Name, version: parameter.Version, status: 'current' }));
      continue;
    }
    if (mode === '--check') {
      console.log(JSON.stringify({ name: parameter.Name, version: parameter.Version, status: 'needs-endpoint-update' }));
      continue;
    }
    const request = { Name: parameter.Name, Value: value, Type: 'SecureString', Overwrite: true, KeyId: meta.KeyId };
    for (const field of ['Description', 'AllowedPattern', 'Tier', 'DataType']) {
      if (meta[field] !== undefined) request[field] = meta[field];
    }
    const result = aws('ssm', 'put-parameter', request);
    const verified = aws('ssm', 'get-parameter', { Name: parameter.Name, WithDecryption: true }).Parameter;
    if (verified.Type !== 'SecureString' || verified.Version !== result.Version || verified.Value !== value) {
      throw new Error('Connection parameter update could not be verified');
    }
    console.log(JSON.stringify({ name: parameter.Name, priorVersion: parameter.Version, version: result.Version, status: 'updated' }));
  }
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  try { main(); } catch {
    console.error('Shared database connection update stopped. Some parameters may have changed; re-run --check. Private values were not published.');
    process.exitCode = 1;
  }
}

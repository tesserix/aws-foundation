import assert from 'node:assert/strict';
import { test } from 'node:test';
import { renameConnection } from '../rename-connection.mjs';

const oldHost = 'mark8ly-development-dbinstance-ddaaokfm.cjyq4ycy6k97.ap-south-1.rds.amazonaws.com';
const newHost = 'development-dbinstance.cjyq4ycy6k97.ap-south-1.rds.amazonaws.com';

test('changes only the verified hostname, preserving encoded credentials, port, database and TLS options', () => {
  const before = `postgres://marketplace_app:p%40ss%3Aword@${oldHost}:5432/mark8ly_marketplace_api?sslmode=require&application_name=backend`;
  assert.equal(renameConnection(before, oldHost, newHost), before.replace(`@${oldHost}`, `@${newHost}`));
});

test('replay leaves an already renamed connection exactly unchanged', () => {
  const value = `postgresql://openfga:p%2Fword@${newHost}/openfga?sslmode=verify-full`;
  assert.equal(renameConnection(value, oldHost, newHost), value);
});

test('does not replace text resembling a hostname inside a password', () => {
  const value = `postgres://postgres:${oldHost}@${oldHost}/mark8ly_marketplace_api?sslmode=require`;
  assert.equal(renameConnection(value, oldHost, newHost), `postgres://postgres:${oldHost}@${newHost}/mark8ly_marketplace_api?sslmode=require`);
});

test('refuses foreign hosts, missing credentials, disabled or ambiguous TLS, wrong ports and non-Postgres URLs', () => {
  for (const value of [
    `postgres://user:pass@foreign.invalid/db?sslmode=require`,
    `postgres://user@${oldHost}/db?sslmode=require`,
    `postgres://user:pass@${oldHost}/db`,
    `postgres://user:pass@${oldHost}/db?sslmode=disable`,
    `postgres://user:pass@${oldHost}/db?sslmode=require&sslmode=disable`,
    `postgres://user:pass@${oldHost}:1234/db?sslmode=require`,
    `https://user:pass@${oldHost}/db?sslmode=require`,
  ]) assert.throws(() => renameConnection(value, oldHost, newHost), /Invalid database connection/);
});

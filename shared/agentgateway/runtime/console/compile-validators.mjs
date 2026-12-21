// Generate static functions from Solo's pinned schema at image build time.
// The browser CSP forbids Ajv's normal runtime compilation with new Function.
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const Ajv = require('ajv/dist/2020');
const standalone = require('ajv/dist/standalone');
const schema = JSON.parse(readFileSync('src/generated/schema.json', 'utf8'));

// Match the upstream sanitizeEmptyEnums transformation.
function sanitize(node) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node.enum) && !node.enum.length) {
    delete node.enum;
    delete node.type;
    node.not = {};
  }
  Object.values(node).forEach(sanitize);
}
sanitize(schema);
const ajv = new Ajv({
  allErrors: true,
  validateFormats: false,
  strict: false,
  inlineRefs: false,
  code: { source: true, esm: true },
});
ajv.addSchema(schema, 'config');
const ids = { root: 'config' };
const lookup = { '': 'root' };
function include(path) {
  const name = 'check' + Object.keys(ids).length;
  ids[name] = 'config#/' + path;
  lookup[path] = name;
}
for (const name of [
  'LocalLLMProvider',
  'LocalGateway',
  'LocalGatewayListener',
  'LocalAPIKey',
  'LocalAttachedRoute',
  'LocalAttachedTCPRoute',
  'LocalRoute',
  'LocalTCPRoute',
  'LocalMcpTarget',
  'LocalLLMModels',
  'LocalLLMVirtualModel',
  'LocalListener',
]) {
  include('$defs/' + name);
}
for (const name of [
  'LocalFrontendPolicies',
  'LocalUIPolicy',
  'LocalLLMPolicy',
  'FilterOrPolicy',
  'LocalGatewayPolicy',
  'TCPFilterOrPolicy',
  'LocalBackendPolicies',
  'LocalTCPBackendPolicies',
]) {
  for (const key of Object.keys(schema.$defs[name].properties))
    include('$defs/' + name + '/properties/' + key);
}
// Ajv's standalone ESM can still reference CommonJS runtime helpers.
const modules = new Map();
const code = standalone(ajv, ids).replace(
  /require\("(ajv\/dist\/runtime\/[\w.-]+)"\)/g,
  (_, path) => {
    if (!modules.has(path)) modules.set(path, 'helper' + modules.size);
    return modules.get(path);
  },
);
if (/\brequire\(|new Function\(/.test(code)) throw Error('Unexpected Ajv runtime dependency');
const imports = Array.from(
  modules,
  ([path, id]) => 'import * as ' + id + ' from "' + path + '";',
).join('\n');
writeFileSync(
  'src/generated/platformValidators.mjs',
  imports +
    '\n' +
    code +
    '\nconst validators={' +
    Object.entries(lookup)
      .map(([path, id]) => JSON.stringify(path) + ':' + id)
      .join(',') +
    '};\n' +
    'export function validatorFor(path){const key=path.join("/"); if(!Object.hasOwn(validators,key))throw Error("Unsupported schema field "+key); return validators[key];}\n',
);

// Keep upstream error formatting. Report errors from the full schema since
// compiling a narrower, input-dependent schema in the browser violates CSP.
let source = readFileSync('src/configValidation.ts', 'utf8');
function replace(start, end, replacement) {
  const i = source.indexOf(start),
    j = source.indexOf(end, i);
  if (i < 0 || j <= i) throw Error('Review upstream validator change at ' + start);
  source = source.slice(0, i) + replacement + source.slice(j);
}
replace(
  'import Ajv2020',
  'import configSchema',
  "import {validatorFor} from './generated/platformValidators.mjs';\n",
);
replace('let validatorPromise:', 'export async function validateGatewayConfig', '');
replace(
  'async function getValidator()',
  'export type ConfigValueError',
  'function getValidator(){return validatorFor([]);}\n',
);
replace('// Validates a value against', 'export function configValueErrors', '');
replace(
  'if (!subschemaAjv)',
  'const errors = validate.errors',
  'const validate=validatorFor(path);\n if (validate(value)) return [];\n ',
);
if (/Ajv2020|subschemaAjv|\.compile\(/.test(source)) throw Error('Unexpected dynamic validator');
writeFileSync('src/configValidation.ts', source);

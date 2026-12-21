// Executed inside the UI build against the pinned schema with runtime compilation disabled.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { validatorFor } from './src/generated/platformValidators.mjs';

const config = JSON.parse(readFileSync('./config.fixture.json', 'utf8'));
const validate = validatorFor(['$defs', 'LocalLLMPolicy', 'properties', 'localRateLimit']);
assert.equal(validate(config.llm.policies.localRateLimit), true);
assert.equal(validate([{ type: 'requests', maxTokens: 'broken' }]), false);
assert.ok(validate.errors.length);
assert.equal(validatorFor([])({ llm: { models: [] } }), true);
assert.equal(validatorFor([])({ llm: { models: 'invalid' } }), false);
assert.throws(() => validatorFor(['missing']));

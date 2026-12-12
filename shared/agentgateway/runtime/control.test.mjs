import test from 'node:test';
import assert from 'node:assert/strict';
import { reconcile } from './control.mjs';
import { BedrockAgentCoreControlClient, CreatePolicyCommand, CreateGatewayRuleCommand } from '@aws-sdk/client-bedrock-agentcore-control';
import { Readable } from 'node:stream';

const base = { RequestType: 'Create', StackId: 'stack-synthetic', LogicalResourceId: 'InputGuard', RequestId: 'request-synthetic', ResourceProperties: { Kind: 'Policy', EngineId: 'engine-synthetic', Name: 'InputGuard', Statement: 'permit(principal, action, resource);' } };

test('creates the extended policy dialect with a deterministic retry identity and waits for ACTIVE', async () => {
  const calls = [];
  const call = async (operation, args) => {
    calls.push([operation, args]);
    if (operation === 'CreatePolicy') return { policyId: 'policy-synthetic' };
    if (operation === 'GetPolicy') return { status: 'ACTIVE' };
    assert.fail(operation);
  };
  const first = await reconcile(base, call);
  await reconcile({ ...base, RequestId: 'another-delivery' }, call);
  assert.equal(first, 'policy-synthetic');
  assert.deepEqual(calls[0][1].definition, { policy: { statement: base.ResourceProperties.Statement } });
  assert.equal(calls[0][1].clientToken, calls[2][1].clientToken);
  assert.equal(calls[1][0], 'GetPolicy');
});

test('updates the owned policy ID and stops on failed policy validation', async () => {
  const calls = [];
  await assert.rejects(reconcile({ ...base, RequestType: 'Update', PhysicalResourceId: 'policy-owned' }, async (operation, args) => {
    calls.push([operation, args]); return operation === 'GetPolicy' ? { status: 'CREATE_FAILED', statusReasons: ['do not expose'] } : {};
  }), /did not become active/);
  assert.equal(calls[0][0], 'UpdatePolicy');
  assert.equal(calls[0][1].policyId, 'policy-owned');
});

test('delete only targets the owned ID and an already-absent resource is success', async () => {
  const calls = [];
  const id = await reconcile({ ...base, RequestType: 'Delete', PhysicalResourceId: 'policy-owned' }, async (operation, args) => {
    calls.push([operation, args]); throw Object.assign(new Error('absent'), { name: 'ResourceNotFoundException' });
  });
  assert.equal(id, 'policy-owned');
  assert.deepEqual(calls, [['DeletePolicy', { policyEngineId: 'engine-synthetic', policyId: 'policy-owned' }]]);
});

test('rejects unsupported resources and does not call AWS', async () => {
  await assert.rejects(reconcile({ ...base, ResourceProperties: { Kind: 'Unknown' } }, async () => assert.fail()), /Unsupported/);
});

test('rate limits bind to the verified JWT client and include token ceilings', async () => {
  let creation;
  const rate = { ...base, ResourceProperties: { Kind: 'RateLimit', GatewayId: 'gateway-owned', Name: 'clients', DimensionKeys: ['$.context.jwt.client_id'], Entries: [{ dimensions: { '$.context.jwt.client_id': 'dev-client' }, requests: [{ rate: 10, period: 'minute' }], tokens: [{ rate: 2000, period: 'minute' }] }] } };
  await reconcile(rate, async (operation, args) => {
    if (operation === 'CreateGatewayRateLimit') { creation = args; return { rateLimitId: 'clients' }; }
    return { status: 'ACTIVE' };
  });
  assert.equal(creation.gatewayIdentifier, 'gateway-owned');
  assert.equal(creation.entries[0].tokens[0].rate, 2000);
  assert.deepEqual(creation.dimensionKeys, ['$.context.jwt.client_id']);
});

test('the pinned AWS SDK serializes the extended policy dialect without dropping it', async () => {
  let payload;
  const client = new BedrockAgentCoreControlClient({
    region: 'ap-southeast-2', credentials: { accessKeyId: 'SYNTHETIC', secretAccessKey: 'synthetic-only' },
    requestHandler: { handle: async request => {
      payload = JSON.parse(Buffer.from(request.body).toString('utf8'));
      return { response: { statusCode: 202, headers: { 'content-type': 'application/json' }, body: Readable.from(['{"policyId":"policy-synthetic"}']) } };
    } },
  });
  await client.send(new CreatePolicyCommand({ policyEngineId: 'engine-synthetic', name: 'SyntheticGuard', definition: { policy: { statement: base.ResourceProperties.Statement } } }));
  assert.deepEqual(payload.definition, { policy: { statement: base.ResourceProperties.Statement } });
});

test('the pinned SDK preserves model routing and fallback fields on the wire', async () => {
  let payload;
  const actions = [{ routeToTarget: { staticRoute: { targetName: 'Vertex', model: 'google/approved', fallback: { triggerOn: { statusCodes: ['429', '503'], errors: ['CONNECTION_ERROR'] }, targetFallback: [{ targetName: 'Bedrock', model: 'approved-bedrock' }] } } } }];
  const client = new BedrockAgentCoreControlClient({
    region: 'ap-southeast-2', credentials: { accessKeyId: 'SYNTHETIC', secretAccessKey: 'synthetic-only' },
    requestHandler: { handle: async request => {
      payload = JSON.parse(Buffer.from(request.body).toString('utf8'));
      return { response: { statusCode: 200, headers: { 'content-type': 'application/json' }, body: Readable.from(['{"ruleId":"rule-synthetic"}']) } };
    } },
  });
  await client.send(new CreateGatewayRuleCommand({ gatewayIdentifier: 'gateway-synthetic', priority: 100, conditions: [{ matchModels: { anyOf: [{ value: 'chat-fast', operator: 'StringEquals' }] } }], actions }));
  assert.deepEqual(payload.actions, actions);
  assert.equal(payload.conditions[0].matchModels.anyOf[0].value, 'chat-fast');
});

import * as sdk from '@aws-sdk/client-bedrock-agentcore-control';
import { createHash } from 'node:crypto';

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const client = new sdk.BedrockAgentCoreControlClient({ maxAttempts: 3, requestHandler: { connectionTimeout: 3000, requestTimeout: 10000 } });
const invoke = (operation, input) => client.send(new sdk[`${operation}Command`](input));

async function active(call, operation, input) {
  for (let attempt = 0; attempt < 50; attempt++) {
    const result = await call(operation, input);
    if (result.status === 'ACTIVE') return;
    if (!['CREATING', 'UPDATING'].includes(result.status)) throw new Error('Resource did not become active');
    await sleep(2000);
  }
  throw new Error('Resource did not become active before the deadline');
}

export async function reconcile(event, call = invoke) {
  const p = event.ResourceProperties;
  if (!['Policy', 'RateLimit', 'ModelRule'].includes(p.Kind)) throw new Error('Unsupported resource kind');
  const token = createHash('sha256').update(`${event.StackId}/${event.LogicalResourceId}`).digest('hex');
  let id = event.PhysicalResourceId;
  const deleting = event.RequestType === 'Delete';
  const creating = event.RequestType === 'Create';
  const base = p.Kind === 'Policy' ? { policyEngineId: p.EngineId } : { gatewayIdentifier: p.GatewayId };
  const idField = { Policy: 'policyId', RateLimit: 'rateLimitId', ModelRule: 'ruleId' }[p.Kind];
  const kind = { Policy: 'Policy', RateLimit: 'GatewayRateLimit', ModelRule: 'GatewayRule' }[p.Kind];
  if (deleting) {
    if (!id || id.startsWith('failed-')) return id ?? `failed-${token}`;
    try { await call(`Delete${kind}`, { ...base, [idField]: id }); }
    catch (error) { if (error.name !== 'ResourceNotFoundException') throw error; }
    return id;
  }
  let settings;
  if (p.Kind === 'Policy') settings = { name: p.Name, definition: { policy: { statement: p.Statement } }, validationMode: 'FAIL_ON_ANY_FINDINGS' };
  if (p.Kind === 'RateLimit') settings = { description: p.Name, dimensionKeys: p.DimensionKeys, entries: p.Entries };
  if (p.Kind === 'ModelRule') settings = { priority: Number(p.Priority), description: p.Name, conditions: p.Conditions, actions: p.Actions };
  if (!creating && p.Kind === 'RateLimit') delete settings.dimensionKeys;
  const result = await call(`${creating ? 'Create' : 'Update'}${kind}`, { ...base, ...settings, ...(creating ? { clientToken: token } : { [idField]: id }) });
  id = result[idField] ?? id;
  if (!id) throw new Error('Service returned no owned resource ID');
  if (p.Kind !== 'ModelRule') {
    try { await active(call, `Get${kind}`, { ...base, [idField]: id }); }
    catch (error) { throw Object.assign(error, { physicalId: id }); }
  }
  return id;
}

export async function handler(event, context) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), Math.max(1000, Math.min(150000, (context?.getRemainingTimeInMillis?.() ?? 180000) - 15000)));
  let physicalId = event.PhysicalResourceId ?? `failed-${createHash('sha256').update(event.StackId + event.LogicalResourceId).digest('hex')}`;
  let status = 'SUCCESS';
  try { physicalId = await reconcile(event, (operation, input) => client.send(new sdk[`${operation}Command`](input), { abortSignal: controller.signal })); }
  catch (error) {
    status = 'FAILED'; physicalId = error.physicalId ?? physicalId;
    console.error(JSON.stringify({ event: 'gateway_config_failed', kind: event.ResourceProperties.Kind, code: /^[A-Za-z]+$/.test(error.name) ? error.name : 'Error' }));
  }
  const response = { Status: status, Reason: status === 'FAILED' ? 'Gateway configuration failed; check resource configuration and scoped deployment permissions' : 'Reconciled', PhysicalResourceId: physicalId, StackId: event.StackId, RequestId: event.RequestId, LogicalResourceId: event.LogicalResourceId };
  clearTimeout(timeout);
  const result = await fetch(event.ResponseURL, { method: 'PUT', headers: { 'content-type': '' }, body: JSON.stringify(response), signal: AbortSignal.timeout(10000) });
  if (!result.ok) throw new Error('Could not acknowledge infrastructure operation');
}

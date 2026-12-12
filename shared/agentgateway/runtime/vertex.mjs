import { AwsClient } from 'google-auth-library';
import { defaultProvider } from '@aws-sdk/credential-provider-node';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const failure = (status, message) => Object.assign(new Error(message), { status });

export function validateRequest(event, config) {
  if (event.requestContext?.http?.method !== 'POST') throw failure(405, 'Method not allowed');
  if (event.rawPath !== '/v1/chat/completions') throw failure(404, 'Not found');
  if (!/^application\/json(?:;|$)/i.test(event.headers?.['content-type'] ?? '')) throw failure(415, 'JSON required');
  if (typeof event.body !== 'string' || Buffer.byteLength(event.body) > 1400000) throw failure(413, 'Request too large');
  const raw = event.isBase64Encoded ? Buffer.from(event.body, 'base64').toString('utf8') : event.body;
  if (Buffer.byteLength(raw) > 1048576) throw failure(413, 'Request too large');
  let body;
  try { body = JSON.parse(raw); } catch { throw failure(400, 'Invalid JSON'); }
  if (!body || !config.models.includes(body.model) || !Array.isArray(body.messages) || body.messages.length < 1 || body.messages.length > 64 || !Number.isInteger(body.max_tokens) || body.max_tokens < 1 || body.max_tokens > config.maxTokens) throw failure(400, 'Invalid model, messages or output token limit');
  if (body.stream !== undefined && typeof body.stream !== 'boolean') throw failure(400, 'Invalid stream option');
  return body;
}

export async function proxyVertex(event, config, deps) {
  const body = validateRequest(event, config);
  let token;
  try {
    token = await deps.token();
    if (!token) throw new Error('Missing token');
  } catch { throw failure(502, 'Model provider authentication unavailable'); }
  try {
    const url = `https://${config.location}-aiplatform.googleapis.com/v1beta1/projects/${config.project}/locations/${config.location}/endpoints/openapi/chat/completions`;
    const response = await deps.fetch(url, {
      method: 'POST', redirect: 'error',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify(body), signal: deps.signal ?? AbortSignal.timeout(config.timeoutMs),
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw failure(response.status === 400 ? 400 : response.status === 429 ? 429 : response.status === 503 || response.status === 504 ? response.status : 502, 'Model provider unavailable');
    }
    return response;
  } catch (error) {
    if (error.status) throw error;
    throw failure(503, 'Model provider unavailable');
  }
}

export function createFederatedAuth(env, credentials) {
  return new AwsClient({
    transporterOptions: { timeout: 10000 },
    audience: env.GCP_WIF_AUDIENCE,
    subject_token_type: 'urn:ietf:params:aws:token-type:aws4_request',
    token_url: 'https://sts.googleapis.com/v1/token',
    service_account_impersonation_url: `https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${env.GCP_SERVICE_ACCOUNT}:generateAccessToken`,
    aws_security_credentials_supplier: {
      getAwsRegion: async () => env.AWS_REGION,
      getAwsSecurityCredentials: async () => {
        const value = await credentials();
        return { accessKeyId: value.accessKeyId, secretAccessKey: value.secretAccessKey, token: value.sessionToken };
      },
    },
  });
}

let auth;
function federatedAuth() {
  auth ??= createFederatedAuth(process.env, defaultProvider());
  return auth;
}

async function serve(event, responseStream) {
  const abort = new AbortController();
  const timer = setTimeout(() => abort.abort(), 110000);
  responseStream.on('close', () => abort.abort());
  let output;
  try {
    const config = { project: process.env.GCP_PROJECT, location: process.env.VERTEX_LOCATION, models: JSON.parse(process.env.VERTEX_MODELS), maxTokens: Number(process.env.MAX_OUTPUT_TOKENS), timeoutMs: 110000 };
    const response = await proxyVertex(event, config, {
      token: async () => (await federatedAuth().getAccessToken()).token,
      fetch: globalThis.fetch, signal: abort.signal,
    });
    output = awslambda.HttpResponseStream.from(responseStream, { statusCode: 200, headers: { 'content-type': response.headers.get('content-type')?.startsWith('text/event-stream') ? 'text/event-stream' : 'application/json', 'cache-control': 'no-store' } });
    await pipeline(Readable.fromWeb(response.body), output, { signal: abort.signal });
  } catch (error) {
    if (output) { output.destroy(); return; }
    const status = error.status ?? 503;
    output = awslambda.HttpResponseStream.from(responseStream, { statusCode: status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } });
    output.end(JSON.stringify({ error: { message: status < 500 ? error.message : 'Model provider unavailable', type: 'gateway_error' } }));
  } finally { clearTimeout(timer); }
}

export const handler = typeof globalThis.awslambda?.streamifyResponse === 'function' ? awslambda.streamifyResponse(serve) : serve;

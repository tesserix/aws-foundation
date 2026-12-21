import { CognitoJwtVerifier } from 'aws-jwt-verify';
import { pipeline } from 'node:stream/promises';

import { bedrockModels, vertexModels } from './models.mjs';

let verifier;
export async function verifiedBrowser(req) {
  const token = req.headers['x-amzn-oidc-accesstoken'];
  if (!process.env.BROWSER_APP || !token) return false;
  verifier ??= CognitoJwtVerifier.create({
    userPoolId: 'ap-south-1_aOLumCLlG',
    tokenUse: 'access',
    clientId: process.env.BROWSER_APP,
    scope: 'openid',
  });
  try {
    // Only the two verified Google identities pass the pool's pre-token hook.
    const claims = await verifier.verify(token);
    return (
      /^google_[0-9]+$/i.test(claims.username) && claims.sub === req.headers['x-amzn-oidc-identity']
    );
  } catch {
    return false;
  }
}

const resources =
  /^config\/resources\/(modelCatalog|(?:llm|mcp|ui|frontend)\.policy|llm\.(?:model|provider|virtualModel|apiKey|settings)|mcp\.(?:target|settings)|traffic\.(?:gateway|route|tcpRoute))(?:\/([A-Za-z0-9_:@.-]+))?$/;
const reads = new Set(['config/resources', 'config/raw', 'costs/models', 'budgets/status']);
const operations = new Set([
  'logs/search',
  'logs/get',
  'logs/tail',
  'logs/analytics/summary',
  'cel',
  'costs/refresh-base',
]);
function permitted(method, path) {
  const match = resources.exec(path);
  if (match && ['.', '..'].includes(match[2])) return false;
  if (method === 'GET') return reads.has(path) || Boolean(match && !match[2]);
  if (method === 'POST') return operations.has(path);
  return Boolean(match && (method === 'PUT' || (method === 'DELETE' && match[2])));
}
export async function manage(req, res, send, verify, signal) {
  const path = req.url.slice('/console/api/'.length);
  const method = req.method;
  if (!permitted(method, path)) return res.writeHead(404).end();
  if (
    (method !== 'GET' && req.headers.origin !== 'https://agentgateway.tesserix.app') ||
    !(await verify(req))
  )
    return res.writeHead(403).end();
  let body;
  if (method === 'PUT' || method === 'POST') {
    if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] ?? ''))
      return res.writeHead(415).end();
    let size = 0;
    const chunks = [];
    for await (const chunk of req) {
      size += chunk.length;
      if (size > 1048576) return res.writeHead(413).end();
      chunks.push(chunk);
    }
    let input;
    try {
      input = JSON.parse(Buffer.concat(chunks).toString());
    } catch {
      return res.writeHead(400).end();
    }
    if (method === 'PUT') {
      // The gateway expands environment references in resource credentials. Keep
      // Platform credentials and non-regional model endpoints out of user data.
      if (!allowedResources(path, input))
        return res.writeHead(403).end('Use a Mumbai model without environment or file credentials.');
    }
    body = JSON.stringify(input);
  }
  const response = await send('http://127.0.0.1:15000/api/' + path, {
    method,
    body,
    signal,
    redirect: 'error',
    headers: { 'content-type': 'application/json' },
  });
  res.setHeader('x-content-type-options', 'nosniff');
  res.setHeader(
    'content-type',
    path === 'logs/tail'
      ? 'text/event-stream'
      : path === 'config/raw'
        ? 'text/plain'
        : 'application/json',
  );
  if (!response.ok) {
    await response.body?.cancel();
    res
      .writeHead(response.status)
      .end('Gateway rejected this operation. Check resource ownership and values.');
    return;
  }
  if (path === 'config/raw') {
    const base = JSON.parse(await response.text());
    delete base.config?.database;
    return res.end(JSON.stringify(base, null, 2));
  }
  res.writeHead(response.status);
  if (response.body) await pipeline(response.body, res, { signal });
  else res.end();
}

function allowedResources(path, input) {
  if (!input || typeof input !== 'object') return false;
  const entries = input.resources ?? [input];
  if (!Array.isArray(entries)) return false;
  return entries.every((entry) => {
    if (!entry?.value) return false;
    const item = entry.value;
    if (/GATEWAY_DATABASE_URL|"file"\s*:|\$\{?AWS_/i.test(JSON.stringify(item))) return false;
    if (!/^config\/resources\/llm\.(model|provider)(\/|$)/.test(path)) return true;
    const params = item.params ?? {};
    if (item.provider === 'bedrock')
      return (
        params.awsRegion === 'ap-south-1' &&
        !params.baseUrl &&
        (!params.model || bedrockModels.includes(params.model))
      );
    return (
      item.provider === 'openai' &&
      params.baseUrl === 'http://127.0.0.1:8081/v1' &&
      (!params.model || vertexModels.includes(params.model))
    );
  });
}

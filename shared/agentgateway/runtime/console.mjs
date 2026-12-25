import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

import { aliases, pricing, cameraProfiles } from './models.mjs';

const instance = randomUUID().slice(0, 8);
const counts = new Map();
export function record(model, status) {
  const row = counts.get(model) ?? { requests: 0, limited: 0, errors: 0 };
  row.requests++;
  if (status === 429) row.limited++;
  else if (status >= 400) row.errors++;
  counts.set(model, row);
}

const types = {
  js: 'text/javascript',
  css: 'text/css',
  woff2: 'font/woff2',
  woff: 'font/woff',
  ttf: 'font/ttf',
  svg: 'image/svg+xml',
  png: 'image/png',
};
async function asset(path, res, authenticated) {
  const match =
    /^\/console\/(assets\/[a-zA-Z0-9_.-]+\.(js|css|woff2|woff|ttf|svg|png)|favicon\.svg|LICENSE)$/.exec(
      path,
    );
  if (
    !match &&
    !/^\/(platform|raw-config|cel|settings|(?:settings|llm|mcp|traffic)\/[a-z-]+)?$/.test(path)
  )
    return res.writeHead(404).end();
  if (!(await authenticated())) return res.writeHead(403).end();
  const file = match ? match[1] : 'index.html';
  const type = match
    ? (types[match[2]] ?? (file === 'LICENSE' ? 'text/plain' : types.svg))
    : 'text/html';
  const data = await readFile(new URL('./dist/' + file, import.meta.url)).catch((e) => {
    if (e.code !== 'ENOENT') throw e;
  });
  if (!data) return res.writeHead(404).end();
  res.setHeader('content-type', type);
  res.setHeader(
    'content-security-policy',
    "default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'self'; worker-src 'self' blob:; font-src 'self' data:; img-src 'self' data:",
  );
  res.end(data);
}

export async function consoleGet(req, res, send, verify) {
  res.setHeader('x-content-type-options', 'nosniff');
  res.setHeader('referrer-policy', 'no-referrer');
  const path = req.url.split('?')[0];
  if (
    ![
      '/console/api/overview',
      '/console/api/runtime',
      '/console/api/config',
      '/console/api/config/effective',
    ].includes(path)
  ) {
    return asset(path, res, () => verify(req));
  }
  // Never forward browser paths, cookies, headers or raw configuration to/from admin.
  const get = async (endpoint) => {
    const response = await send('http://127.0.0.1:15000/api/' + endpoint, {
      redirect: 'error',
      signal: AbortSignal.timeout(2500),
    });
    if (!response.ok) throw Error('Gateway unavailable');
    return response.json();
  };
  res.setHeader('content-type', 'application/json');
  if (path.endsWith('/runtime')) {
    const { build, configReload, ui, config } = await get('runtime');
    return res.end(
      JSON.stringify({
        build,
        ui,
        config,
        configReload: { synchronized: configReload.synchronized, lastError: null },
      }),
    );
  }
  const effective = await get(path === '/console/api/config' ? 'config' : 'config/effective');
  const { llm } = effective;
  if (!path.endsWith('/overview') && (await verify(req))) {
    delete effective.config?.database;
    return res.end(JSON.stringify(effective));
  }
  const models = llm.models
    .filter((m) => aliases.includes(m.name) || (path.endsWith('/overview') &&
      Object.hasOwn(cameraProfiles, m.name) && cameraProfiles[m.name] === m.params.model))
    .map(({ name, provider, params }) => ({ name, provider, params: { model: params.model } }));
  if (!path.endsWith('/overview')) return res.end(JSON.stringify({ llm: { models } }));
  const { build, configReload } = await get('runtime');
  const health = await send('http://127.0.0.1:15021/healthz/ready', {
    signal: AbortSignal.timeout(2000),
  });
  await health.body?.cancel();
  const routes = models.map(({ name, provider, params }) => ({
    name,
    model: params.model,
    ...pricing(provider, params.model),
    ...(counts.get(name) ?? { requests: 0, limited: 0, errors: 0 }),
  }));
  const limits = llm.policies.localRateLimit.map(({ type, maxTokens, fillInterval }) => ({
    type,
    maxTokens,
    fillInterval,
  }));
  res.end(
    JSON.stringify({
      instance,
      version: build.version,
      ready: health.ok,
      synced: configReload.synchronized,
      routes,
      limits,
    }),
  );
}

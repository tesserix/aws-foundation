import { createServer, request } from 'node:http';
import { pathToFileURL } from 'node:url';
import { verifiedBrowser } from './management.mjs';

const catalog = 'aregistry.tesserix.app';
const key = 'x-agentic-registry-deploy-key';

// Only this process listens on the task ENI. Rebuild headers from scratch so
// neither caller can supply the loopback server's trusted identity headers.
export async function registryHeaders(req, verify = verifiedBrowser) {
  const { headers: h, method, url } = req;
  const out = {};
  for (const k of ['accept', 'content-type', 'if-none-match', 'idempotency-key'])
    if (h[k]) out[k] = h[k];
  if (method === 'GET' && url === '/healthz') return {};
  if (/^publish-aregistry\.tesserix\.app(:8443)?$/.test(h.host)) {
    if (method !== 'POST' || url !== '/v0/apply' || !h[key]) return null;
    return { ...out, [key]: h[key] };
  }
  if (h.host !== catalog && h.host !== catalog + ':443') return null;
  if (method !== 'GET' && (h.origin !== 'https://' + catalog || !url.startsWith('/v0/')))
    return null;
  if (!(await verify(req))) return null;
  return {
    ...out,
    'x-forwarded-user': h['x-amzn-oidc-identity'],
    'x-forwarded-groups': 'registry:admin',
    'x-forwarded-tenant': 'platform',
    'x-forwarded-host': catalog,
    'x-forwarded-proto': 'https',
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  createServer(async (req, res) => {
    const headers = await registryHeaders(req).catch(() => null);
    if (!headers) return res.writeHead(403).end();
    const backend = request(
      { host: '127.0.0.1', port: 8081, path: req.url, method: req.method, headers },
      (up) => {
        res.writeHead(up.statusCode, { ...up.headers, 'cache-control': 'private, no-store' });
        up.on('error', () => res.destroy()).pipe(res);
      },
    );
    backend.on('error', () => {
      if (!res.headersSent) res.writeHead(502);
      res.end();
    });
    res.on('close', () => backend.destroy());
    req.on('error', () => backend.destroy()).pipe(backend);
  }).listen(8080);
}

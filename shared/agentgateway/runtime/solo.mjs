import routes from './models.json' with { type: 'json' };
import { attachLive } from './live.mjs';
import { synthesize } from './speech.mjs';
// ECS shares localhost between the policy gateway and this adapter.
import { allowChatOrigin } from './cors.mjs';
import { machine, audit, admin, capacity, guard, validSpeech } from './controls.mjs';
import { manage, verifiedBrowser } from './management.mjs';
import { consoleGet, record } from './console.mjs';
import { createServer } from 'node:http';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { pathToFileURL } from 'node:url';
import { defaultProvider } from '@aws-sdk/credential-provider-node';
import { createFederatedAuth, proxyVertex, validateRequest } from './vertex.mjs';

import { aliases, vertexModels } from './models.mjs';

let auth;
const upstream = 'http://127.0.0.1:4000/v1/chat/completions';
const chat = { models: aliases, maxTokens: 4096 };
const vertex = {
  models: vertexModels,
  maxTokens: 4096,
  project: 'tesseracthub-480811',
  location: 'asia-south1',
  timeoutMs: 110000,
};

async function accessToken() {
  auth ??= createFederatedAuth(process.env, defaultProvider());
  return (await auth.getAccessToken()).token;
}

export function handler(
  internal,
  send = fetch,
  token = accessToken,
  verifyBrowser = verifiedBrowser,
  identify = machine,
  write = (event) => console.log(JSON.stringify(event)),
) {
  const enter = capacity();
  return async (req, res) => {
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), 110000);
    res.on('close', () => abort.abort());
    res.setHeader('cache-control', 'no-store');
    try {
      if (!internal && req.method === 'GET' && req.url === '/ready') {
        const health = await send('http://127.0.0.1:15021/healthz/ready', {
          signal: AbortSignal.timeout(2000),
        });
        await health.body?.cancel();
        res.writeHead(health.ok ? 200 : 503).end();
        return;
      }
      const eventLog =
        !internal && (req.method !== 'GET' || req.url.startsWith('/console/api/'))
          ? audit(req, res, write)
          : {};
      const verify = async (req) => {
        if (!(await verifyBrowser(req))) return false;
        eventLog.actor = admin(req);
        return true;
      };
      if (!internal && req.url.startsWith('/console/api/')) {
        eventLog.operation = ['GET', 'POST', 'PUT', 'DELETE'].includes(req.method)
          ? 'console-' + req.method
          : 'other';
        if (req.method === 'GET' && !(await verify(req))) return res.writeHead(403).end();
      }
      if (
        !internal &&
        req.url.startsWith('/console/api/') &&
        ![
          '/console/api/runtime',
          '/console/api/overview',
          '/console/api/config',
          '/console/api/config/effective',
        ].includes(req.url)
      )
        return await manage(req, res, send, verify, abort.signal);
      if (!internal && req.method === 'GET') return await consoleGet(req, res, send, verify);
      const browser = !internal && req.method === 'POST' && req.url === '/console/chat';
      if (!internal) eventLog.operation = browser ? 'playground' : 'chat';
      if (browser && req.headers.origin !== 'https://agentgateway.tesserix.app')
        return res.writeHead(403).end();
      if (
        !internal &&
        req.url === '/v1/chat/completions' &&
        ['OPTIONS', 'POST'].includes(req.method)
      ) {
        if (req.method === 'OPTIONS') eventLog.operation = 'preflight';
        if (!(await allowChatOrigin(req, res, send))) return res.writeHead(403).end();
        if (req.method === 'OPTIONS') return res.writeHead(204).end();
      }
      const speech = !internal && req.method === 'POST' && req.url === '/v1/speech';
      if (speech) eventLog.operation = 'speech';
      const bearer = browser ? req.headers['x-amzn-oidc-accesstoken'] : req.headers.authorization;
      if (!browser && !speech && (req.method !== 'POST' || req.url !== '/v1/chat/completions'))
        return res.writeHead(404).end();
      if (!internal && !bearer) return res.writeHead(401).end();
      if (!internal) {
        if (browser) {
          if (!(await verify(req))) return res.writeHead(403).end();
        } else {
          const actor = await identify(bearer);
          if (!actor) return res.writeHead(401).end();
          eventLog.actor = actor;
          if (actor === 'roamie-api-production') {
            const trace = req.headers['x-roamie-trace'];
            eventLog.traceId = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(trace ?? '')
              ? trace
              : eventLog.requestId;
          }
          if (speech && actor !== 'roamie-api-production') return res.writeHead(403).end();
        }
        if (res.destroyed) return;
        const release = enter(eventLog.actor);
        if (!release) return res.writeHead(429, { 'retry-after': '2' }).end();
        res.once('close', release);
      }
      const chunks = [];
      let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > (speech ? 8192 : 1048576)) return res.writeHead(413).end();
        chunks.push(chunk);
      }
      const event = {
        rawPath: browser ? '/v1/chat/completions' : req.url,
        requestContext: { http: { method: req.method } },
        headers: req.headers,
        body: Buffer.concat(chunks).toString('utf8'),
      };
      let response;
      if (speech) {
        if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] ?? ''))
          return res.writeHead(415).end();
        let input;
        try {
          input = JSON.parse(event.body);
        } catch {
          return res.writeHead(400).end();
        }
        if (!validSpeech(input)) return res.writeHead(400).end();
        eventLog.guard = 'passed';
        eventLog.model = 'gemini-3.8-flash-tts';
        const credential = await token();
        if (!credential) return res.writeHead(502).end();
        response = await synthesize(
          input,
          vertex.project,
          credential,
          send,
          abort.signal,
          eventLog,
          write,
        );
        record(eventLog.model, response.status);
      } else if (internal) {
        response = await proxyVertex(event, vertex, {
          token,
          fetch: send,
          signal: abort.signal,
        });
      } else {
        const body = validateRequest(event, chat);
        eventLog.model = body.model;
        const blocked = guard(body, eventLog.actor, browser);
        if (blocked) {
          eventLog.guard = 'blocked';
          return res.writeHead(blocked).end();
        }
        eventLog.guard = 'passed';
        if (browser && (body.max_tokens > 1024 || body.stream || body.response_format))
          return res.writeHead(400).end();
        res.once('finish', () => record(eventLog.model, res.statusCode));
        const format = body.response_format;
        if (
          format !== undefined &&
          (body.model !== 'vertex-chat' ||
            format?.type !== 'json_schema' ||
            format.json_schema?.schema?.type !== 'object' ||
            !/^[A-Za-z0-9_-]{1,64}$/.test(format.json_schema?.name ?? ''))
        )
          return res.writeHead(400).end();
        if (
          Object.keys(body).some(
            (key) =>
              ![
                'model',
                'messages',
                'max_tokens',
                'temperature',
                'stream',
                'response_format',
              ].includes(key),
          )
        ) {
          return res.writeHead(400).end();
        }
        const dispatch = (model) =>
          send(upstream, {
            method: 'POST',
            redirect: 'error',
            signal: abort.signal,
            headers: {
              'content-type': 'application/json',
              'x-platform-actor': eventLog.actor,
              'x-request-id': eventLog.requestId,
              ...(browser
                ? { authorization: 'Bearer ' + bearer, 'x-platform-console': '1' }
                : { authorization: bearer }),
            },
            body: JSON.stringify({ ...body, model }),
          });
        response = await dispatch(body.model);
        if (eventLog.actor === 'roamie-api-production') {
          eventLog.attempt = 1;
          if ([500, 502, 503, 504].includes(response.status) && !abort.signal.aborted) {
            write({ ...eventLog, event: 'gateway_attempt', status: response.status });
            await response.body?.cancel();
            eventLog.model = 'vertex-flash';
            eventLog.attempt = 2;
            response = await dispatch(eventLog.model);
          }
          if (response.ok) {
            const chunks = [];
            let size = 0;
            for await (const chunk of response.body) {
              size += chunk.length;
              if (size > 3 * 1024 * 1024) throw Error('oversize response');
              chunks.push(chunk);
            }
            const bytes = Buffer.concat(chunks);
            const { usage, model } = JSON.parse(bytes);
            const rate =
              Object.values(routes).find((r) => r.model === model) ??
              (!model || model === eventLog.model ? routes[eventLog.model] : null);
            if (rate) eventLog.upstreamModel = rate.model;
            const input = usage?.prompt_tokens,
              output = usage?.completion_tokens;
            if ([input, output].every((n) => Number.isSafeInteger(n) && n >= 0)) {
              Object.assign(eventLog, { inputTokens: input, outputTokens: output });
              if (rate) eventLog.estimatedUsd = (input * rate.input + output * rate.output) / 1e6;
            }
            return res.writeHead(200, { 'content-type': 'application/json' }).end(bytes);
          }
        }
      }
      if (!response.ok) {
        await response.body?.cancel();
        if (response.status === 429) res.setHeader('retry-after', '60');
        return res.writeHead(response.status).end();
      }
      res.setHeader(
        'content-type',
        response.headers.get('content-type')?.startsWith('text/event-stream')
          ? 'text/event-stream'
          : 'application/json',
      );
      await pipeline(Readable.fromWeb(response.body), res, { signal: abort.signal });
    } catch (error) {
      if (res.headersSent) res.destroy();
      else res.writeHead(error.status ?? 502).end();
    } finally {
      clearTimeout(timer);
    }
  };
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  createServer({ requestTimeout: 15000 }, handler(true)).listen(8081, '127.0.0.1');
  const edge = createServer({ requestTimeout: 15000 }, handler(false));
  attachLive(edge);
  edge.listen(8080, '0.0.0.0');
}

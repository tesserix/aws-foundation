import { startCameraRoutes } from './catalog.mjs';
// ECS shares localhost between the policy gateway and this adapter.
import { allowChatOrigin } from './cors.mjs';
import { machine, audit, admin, capacity, guard, validSpeech, KORA_ACTORS, blockedActors } from './controls.mjs';
import { manage, verifiedBrowser } from './management.mjs';
import { liveCatalog } from './live-catalog.mjs';
import { consoleGet, record } from './console.mjs';
import { createServer } from 'node:http';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { pathToFileURL } from 'node:url';
import { defaultProvider } from '@aws-sdk/credential-provider-node';
import { createFederatedAuth, proxyVertex, validateRequest } from './vertex.mjs';

import { aliases, marketingProfiles, vertexModels, pricing, agentRoute } from './models.mjs';

let auth;
const upstream = 'http://127.0.0.1:4000/v1/chat/completions';
const chat = { models: [...aliases, 'auto'], maxTokens: 4096 };
const marketingChat = { ...chat, models: [...chat.models, ...Object.keys(marketingProfiles)] };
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

// Forward unchanged. Only bounded usage metadata is retained in the audit event.
async function* meter(source, event) {
  const parts = [];
  let size = 0;
  for await (const chunk of source) {
    size += chunk.length;
    if (size <= 262144) parts.push(chunk);
    yield chunk;
  }
  if (size > 262144) return;
  try {
    const {model, usage} = JSON.parse(Buffer.concat(parts).toString('utf8'));
    const input = usage?.prompt_tokens;
    const output = usage?.completion_tokens;
    if (![input, output].every(n => Number.isSafeInteger(n) && n >= 0)) return;
    event.inputTokens = input;
    event.outputTokens = output;
    const provider = (event.model === 'bedrock-chat' || Object.hasOwn(marketingProfiles, event.model) || event.model === 'bedrock-gpt-oss-120b' || event.model.startsWith('roamie-india-') || event.model.startsWith('pawsense-india-')) ? 'bedrock' : 'openai';
    const rate = pricing(provider, model).usdPerMillion;
    if (rate) event.estimatedUsd = (input * rate.input + output * rate.output) / 1e6;
  } catch {
    // Missing usage must not fail delivery or be recorded as zero cost.
  }
}

export function handler(
  internal,
  send = fetch,
  token = accessToken,
  verifyBrowser = verifiedBrowser,
  identify = machine,
  write = (event) => console.log(JSON.stringify(event)),
  discover = liveCatalog,
  isBlocked = blockedActors(),
) {
  const enter = capacity();
  let busy = false;
  let nextCatalog = 0;
  return async (req, res) => {
    const abort = new AbortController();
    const catalog = !internal && req.url === '/console/api/inventory';
    const timer = setTimeout(() => abort.abort(), catalog ? 300000 : 110000);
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
      let session;
      const verify = async (req) => {
        session ??= await verifyBrowser(req);
        if (!session) return false;
        eventLog.actor = admin(req);
        return true;
      };
      if (!internal && req.url.startsWith('/console/api/')) {
        eventLog.operation = ['GET', 'POST', 'PUT', 'DELETE'].includes(req.method)
          ? 'console-' + req.method
          : 'other';
        if (req.method === 'GET' && !(await verify(req))) return res.writeHead(403).end();
      }
      if (catalog) {
        if (req.method !== 'POST') return res.writeHead(405, {allow:'POST'}).end();
        if (req.headers.origin !== 'https://agentgateway.tesserix.app' || !(await verify(req)))
          return res.writeHead(403).end();
        if (busy || Date.now() < nextCatalog)
          return res.writeHead(429, {'retry-after':'60'}).end();
        busy = true;
        nextCatalog = Date.now() + 60000;
        res.setHeader('content-type','application/json');
        // JSON whitespace keeps the ALB connection open during long publisher listings.
        const heartbeat = setInterval(() => res.write(' '), 30000);
        try {
          const result = await discover(token,abort.signal,send);
          return res.end(JSON.stringify(result));
        } finally {
          clearInterval(heartbeat);
          busy = false;
        }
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
          if (await isBlocked(actor)) {
            Object.assign(eventLog, { guard: 'blocked', blockedBy: 'kill-switch' });
            return res.writeHead(403, { 'content-type': 'application/json' })
              .end(JSON.stringify({ error: { type: 'blocked', message: "This app's AI access is switched off." } }));
          }
          if (actor === 'pawsense-api-production') {
            const run = req.headers['x-agent-run-id'];
            if (req.headers['x-product-id'] !== 'pawsense' ||
                !['pawsense-body-language','pawsense-vet-intake'].includes(req.headers['x-agent-id']) ||
                !['1.0.0','2.0.0'].includes(req.headers['x-agent-version']) ||
                !/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/.test(run ?? ''))
              return res.writeHead(403).end();
            Object.assign(eventLog, {productId:'pawsense',agentId:req.headers['x-agent-id'],
              agentVersion:req.headers['x-agent-version'],agentRunId:run});
          }
          if (speech && !KORA_ACTORS.has(actor)) return res.writeHead(403).end();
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
        try { input = JSON.parse(event.body); } catch { return res.writeHead(400).end(); }
        if (!validSpeech(input)) return res.writeHead(400).end();
        eventLog.guard = 'passed';
        eventLog.model = 'gemini-3.8-flash-tts';
        const credential = await token();
        if (!credential) return res.writeHead(502).end();
        response = await send(
          `https://aiplatform.googleapis.com/v1/projects/${vertex.project}/locations/global/publishers/google/models/${eventLog.model}:generateContent`,
          {
            method: 'POST', redirect: 'error',
            signal: AbortSignal.any([abort.signal, AbortSignal.timeout(20000)]),
            headers: { authorization: 'Bearer ' + credential, 'content-type': 'application/json' },
            body: JSON.stringify({
              contents: [{ role: 'user', parts: [{ text: input.text }] }],
              generationConfig: {
                responseModalities: ['AUDIO'],
                speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: input.voice } } },
              },
            }),
          },
        );
      } else if (internal) {
        response = await proxyVertex(event, vertex, {
          token,
          fetch: send,
          signal: abort.signal,
        });
      } else {
        const marketing = eventLog.actor === 'mothersden-marketing-production';
        const body = validateRequest(event, marketing ? marketingChat : chat);
        if (marketing && body.model === 'auto') return res.writeHead(403).end();
        if (body.model === 'auto' && eventLog.actor !== 'pawsense-api-production') {
          body.model = agentRoute(body);
          eventLog.routing = 'auto';
        }
        eventLog.model = body.model;
        const blocked = guard(body, eventLog.actor, browser, eventLog.agentVersion, eventLog.agentId);
        if (blocked) {
          eventLog.guard = 'blocked';
          return res.writeHead(blocked).end();
        }
        eventLog.guard = 'passed';
        if (browser && (body.max_tokens > 1024 || body.stream || body.response_format))
          return res.writeHead(400).end();
        res.once('finish', () => record(body.model, res.statusCode));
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
        if (KORA_ACTORS.has(eventLog.actor) &&
            body.messages[1]?.content?.[0]?.type === 'image_url') {
          eventLog.operation = 'camera';
          const cameraRoutes = {
            roamie_photo:'vertex-chat',
            roamie_photo_dense:'vertex-flash',
            roamie_photo_in_v1_claude:'roamie-india-claude',
            roamie_photo_in_v1_openai:'roamie-india-openai',
          };
          body.model = cameraRoutes[format.json_schema.name];
          eventLog.model = body.model;
        }
        const invoke = signal => send(upstream, {
          method: 'POST',
          redirect: 'error',
          signal,
          headers: {
            'content-type': 'application/json',
            'x-platform-actor': eventLog.actor,
            'x-request-id': eventLog.requestId,
            ...(browser
              ? { authorization: 'Bearer ' + bearer, 'x-platform-console': '1' }
              : { authorization: bearer }),
          },
          body: JSON.stringify(body),
        });
        if (eventLog.actor !== 'pawsense-api-production') {
          response = await invoke(abort.signal);
        } else {
          eventLog.operation = eventLog.agentId === 'pawsense-vet-intake' ? 'vet-intake' : 'observation';
          const clinical = eventLog.operation === 'vet-intake' && eventLog.agentVersion === '2.0.0';
          const textOnly = clinical && body.messages[1].content.length === 1;
          const original = textOnly ? structuredClone(body) : null;
          const cueBudget = body.max_tokens;
          const textModel = process.env.PAWSENSE_SONNET_56 === 'enabled'
            ? 'pawsense-india-sonnet-56' : 'bedrock-gpt-oss-120b';
          body.model = eventLog.model = textOnly ? textModel : 'vertex-flash';
          if (textOnly) {
            // Converse receives the validated text contract without Vertex schema options.
            body.messages[1].content = body.messages[1].content[0].text;
            delete body.response_format;
            delete body.temperature;
          }
          body.max_tokens = 2048;
          const timed = () => invoke(AbortSignal.any([abort.signal, AbortSignal.timeout(8000)]));
          try {
            response = await timed();
          } catch (error) {
            if (error.name !== 'TimeoutError' || abort.signal.aborted) throw error;
          }
          // Never bypass an auth denial, safety refusal, invalid input or shared quota.
          if (clinical && !textOnly && !response) return res.writeHead(504).end();
          if ((!clinical || textOnly) && (!response || [503,504].includes(response.status))) {
            eventLog.primaryStatus = response?.status ?? 'timeout';
            await response?.body?.cancel();
            abort.signal.throwIfAborted();
            if (original) Object.assign(body, original);
            body.model = eventLog.model = textOnly ? 'vertex-flash' : 'pawsense-india-claude';
            body.max_tokens = textOnly ? 2048 : cueBudget;
            response = await timed();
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
      const stream = Readable.fromWeb(response.body);
      if (['roamie-api-production','pawsense-api-production','mothersden-marketing-production'].includes(eventLog.actor) && !speech && !internal) {
        await pipeline(stream, source => meter(source, eventLog), res, { signal: abort.signal });
      } else {
        await pipeline(stream, res, { signal: abort.signal });
      }
    } catch (error) {
      if (res.headersSent) res.destroy();
      else res.writeHead(error.status ?? 502).end();
    } finally {
      clearTimeout(timer);
    }
  };
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  void startCameraRoutes();
  createServer({ requestTimeout: 15000 }, handler(true)).listen(8081, '127.0.0.1');
  createServer({ requestTimeout: 15000 }, handler(false)).listen(8080, '0.0.0.0');
}

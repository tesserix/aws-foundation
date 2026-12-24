import { randomUUID } from 'node:crypto';
import { PassThrough } from 'node:stream';
import { WebSocketServer } from 'ws';
import {
  TranscribeStreamingClient,
  StartStreamTranscriptionCommand,
} from '@aws-sdk/client-transcribe-streaming';
import { record } from './console.mjs';

const client = new TranscribeStreamingClient({ region: 'ap-south-1', maxAttempts: 1 });
const locales = new Map(
  Object.entries({
    en: 'en-US',
    fr: 'fr-FR',
    es: 'es-US',
    hi: 'hi-IN',
    de: 'de-DE',
    it: 'it-IT',
    ja: 'ja-JP',
    pt: 'pt-BR',
    ko: 'ko-KR',
    zh: 'zh-CN',
  }),
);
const model = 'transcribe-streaming';
const frameBytes = 3200;
async function authorize(token) {
  const res = await fetch('https://roamie-api.tesserix.app/v1/talk/live', {
    method: 'POST',
    headers: { authorization: token },
    redirect: 'error',
    signal: AbortSignal.timeout(4000),
  });
  await res.body?.cancel();
  return res.status === 204;
}

export async function recognize(input, languages, partial, signal) {
  async function* events() {
    for await (const AudioChunk of input) yield { AudioEvent: { AudioChunk } };
  }
  const out = await client.send(
    new StartStreamTranscriptionCommand({
      IdentifyLanguage: true,
      LanguageOptions: languages,
      MediaEncoding: 'pcm',
      MediaSampleRateHertz: 16000,
      AudioStream: events(),
    }),
    { abortSignal: signal },
  );
  let text = '',
    pending = false;
  for await (const event of out.TranscriptResultStream) {
    for (const result of event.TranscriptEvent?.Transcript?.Results ?? []) {
      const best = result.Alternatives?.[0];
      if (!best?.Transcript?.trim()) continue;
      const phrase = (text + ' ' + best.Transcript).trim();
      if (phrase.length > 1000) throw Error('length');
      pending = result.IsPartial;
      if (pending) partial(phrase);
      else {
        if (best.Items?.some((item) => item.Confidence != null && item.Confidence < 0.75))
          throw Error('uncertain');
        text = phrase;
      }
    }
  }
  if (!text || pending) throw Error('incomplete');
  return text;
}

export function attachLive(
  server,
  {
    authorize: permit = authorize,
    recognize: transcribe = recognize,
    write = (row) => console.log(JSON.stringify(row)),
    limit = 20,
  } = {},
) {
  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: frameBytes,
    perMessageDeflate: false,
  });
  let pending = 0;
  const sample = setInterval(
    () =>
      write({
        _aws: {
          Timestamp: Date.now(),
          CloudWatchMetrics: [
            {
              Namespace: 'Tesserix/Gateway',
              Dimensions: [['Service']],
              Metrics: [{ Name: 'LiveSockets', Unit: 'Count' }],
            },
          ],
        },
        Service: 'agentgateway-mumbai',
        LiveSockets: wss.clients.size,
      }),
    30000,
  );
  sample.unref();
  server.once('close', () => clearInterval(sample));
  server.on('upgrade', async (req, socket, head) => {
    const reject = (code) => {
      write({ event: 'gateway', operation: 'handshake', status: code, requestId: randomUUID() });
      socket.setTimeout(2000, () => socket.destroy());
      socket.end('HTTP/1.1 ' + code + ' Rejected\r\nConnection: close\r\n\r\n');
    };
    socket.on('error', () => socket.destroy());
    if (
      req.method !== 'GET' ||
      req.url !== '/v1/roamie/live' ||
      (req.headers.origin &&
        /^https?:/.test(req.headers.origin) &&
        req.headers.origin !== 'https://agentgateway.tesserix.app')
    )
      return reject(404);
    const token = req.headers.authorization;
    if (!/^Bearer [^\s,]{1,16384}$/.test(token ?? '')) return reject(401);
    if (wss.clients.size + pending >= limit) return reject(429);
    pending++;
    let allowed = false;
    try {
      allowed = await permit(token);
    } catch {
    } finally {
      pending--;
    }
    if (socket.destroyed) return;
    if (!allowed) return reject(401);
    wss.handleUpgrade(req, socket, head, (ws) => {
      let current,
        first = true,
        closed = false;
      const connection = randomUUID();
      const lifetime = setTimeout(() => stop(1001), 600000);
      const idle = setTimeout(() => stop(1001), 60000);
      function report(t, status) {
        if (t.reported) return;
        t.reported = true;
        const seconds = t.started ? Math.max(15, Math.ceil(t.frames / 10)) : 0;
        record(model, status);
        write({
          event: 'gateway',
          requestId: t.id,
          traceId: t.id,
          connection,
          actor: 'roamie-api-production',
          operation: 'recognition',
          provider: 'aws',
          region: 'ap-south-1',
          model,
          status,
          audioMs: t.frames * 100,
          billableSeconds: seconds,
          estimatedUsd: seconds * 0.0001667,
          durationMs: Math.round(performance.now() - t.start),
        });
      }
      function stop(code, status = 499) {
        if (closed) return;
        closed = true;
        clearTimeout(lifetime);
        clearTimeout(idle);
        if (current) {
          current.abort.abort();
          current.input.destroy();
          clearTimeout(current.timer);
          report(current, status);
        }
        ws.close(code);
      }
      function send(data) {
        if (closed || ws.readyState !== 1) return;
        if (ws.bufferedAmount > 16384) return stop(1013, 429);
        ws.send(JSON.stringify(data));
      }
      async function run(t) {
        try {
          if (!first && !(await permit(token))) return stop(1008, 403);
          if (closed) return;
          first = false;
          t.started = true;
          const text = await transcribe(
            t.input,
            t.langs,
            (partial) => {
              if (!t.ending) send({ partial });
            },
            t.abort.signal,
          );
          if (closed) return;
          if (!t.ending || !text) return stop(1011, 502);
          clearTimeout(t.timer);
          report(t, 200);
          current = undefined;
          send({ final: text, requestId: t.id });
        } catch {
          stop(1011, 502);
        }
      }
      ws.on('error', () => stop(1008, 400));
      ws.on('close', () => stop(1000));
      ws.on('message', (data, binary) => {
        if (closed) return;
        idle.refresh();
        if (!current) {
          if (binary || data.length > 120) return stop(1008, 400);
          let start;
          try {
            start = JSON.parse(data.toString());
          } catch {
            return stop(1008, 400);
          }
          const a = locales.get(start?.mine),
            b = locales.get(start?.partner);
          if (!a || !b || a === b || Object.keys(start).length !== 2) return stop(1008, 400);
          current = {
            id: randomUUID(),
            start: performance.now(),
            langs: a + ',' + b,
            frames: 0,
            input: new PassThrough({ objectMode: true, highWaterMark: 12 }),
            abort: new AbortController(),
            timer: setTimeout(() => stop(1008, 408), 35000),
          };
          return;
        }
        const t = current;
        if (t.ending) return stop(1008, 400);
        if (binary) {
          if (
            data.length !== frameBytes ||
            ++t.frames > 300 ||
            t.frames > 10 + (performance.now() - t.start) / 100
          )
            return stop(1008, 400);
          if (!t.input.write(data)) return stop(1013, 429);
          if (t.frames === 1) void run(t);
        } else {
          if (data.toString() !== 'end' || t.frames < 2) return stop(1008, 400);
          t.ending = true;
          t.input.end();
          clearTimeout(t.timer);
          t.timer = setTimeout(() => stop(1011, 504), 4000);
        }
      });
    });
  });
  return wss;
}

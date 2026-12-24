// List prices in USD per million tokens. Promotional credits are excluded.
export const voices = {
  'gemini-3.8-flash-tts': 18,
  'gemini-3.8-flash-lite-tts': 12,
};

export async function synthesize(input, project, credential, send, signal, audit, write) {
  const models = Object.keys(voices);
  if (process.env.ROAMIE_SPEECH_TIER === 'economy') models.reverse();
  const body = JSON.stringify({
    contents: [{ role: 'user', parts: [{ text: input.text }] }],
    generationConfig: {
      responseModalities: ['AUDIO'],
      speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: input.voice } } },
    },
  });
  for (const [i, model] of models.entries()) {
    const started = performance.now();
    const row = {
      event: 'gateway_usage',
      operation: 'speech',
      actor: 'roamie-api-production',
      traceId: audit.traceId,
      requestId: audit.requestId,
      provider: 'vertex',
      model,
      attempt: i + 1,
      region: 'global',
    };
    audit.model = model;
    try {
      const response = await send(
        'https://aiplatform.googleapis.com/v1/projects/' +
          project +
          '/locations/global/publishers/google/models/' +
          model +
          ':generateContent',
        {
          method: 'POST',
          redirect: 'error',
          signal: AbortSignal.any([signal, AbortSignal.timeout(i ? 9500 : 10000)]),
          headers: { authorization: 'Bearer ' + credential, 'content-type': 'application/json' },
          body,
        },
      );
      row.status = response.status;
      if (!response.ok) {
        if (i || ![429, 500, 502, 503, 504].includes(response.status)) return response;
        await response.body?.cancel();
        continue;
      }
      // Unary output only. Never retry after committing audio to a caller.
      const chunks = [];
      let size = 0;
      for await (const chunk of response.body) {
        size += chunk.length;
        if (size > 3 * 1024 * 1024) throw new Error('oversize response');
        chunks.push(chunk);
      }
      const bytes = Buffer.concat(chunks);
      const usage = JSON.parse(bytes).usageMetadata;
      if (
        Number.isSafeInteger(usage?.promptTokenCount) &&
        Number.isSafeInteger(usage?.candidatesTokenCount)
      ) {
        row.inputTokens = usage.promptTokenCount;
        row.outputTokens = usage.candidatesTokenCount;
        row.estimatedUsd = (row.inputTokens + row.outputTokens * voices[model]) / 1e6;
      }
      return new Response(bytes, { headers: { 'content-type': 'application/json' } });
    } catch (error) {
      row.status = signal.aborted ? 499 : 502;
      if (i || signal.aborted || !(error instanceof TypeError || error.name === 'TimeoutError'))
        throw error;
    } finally {
      write({ ...row, durationMs: Math.round(performance.now() - started) });
    }
  }
}

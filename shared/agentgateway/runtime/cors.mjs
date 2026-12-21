// Read the effective native policy so admin edits and revocations apply without a redeploy.
// Never copy arbitrary config or origin values into response headers.
export async function allowChatOrigin(req, res, send) {
  const origin = req.headers.origin;
  const preflight = req.method === 'OPTIONS';
  res.setHeader('vary', 'Origin, Access-Control-Request-Method, Access-Control-Request-Headers');
  if (!origin && !preflight) return true;
  if (!origin || !/^https:\/\/[a-z0-9.-]+$/.test(origin)) return false;
  const result = await send('http://127.0.0.1:15000/api/config/effective', {
    redirect: 'error',
    signal: AbortSignal.timeout(2000),
  });
  if (!result.ok) {
    await result.body?.cancel();
    return false;
  }
  const cors = (await result.json()).llm?.policies?.cors;
  if (
    !Array.isArray(cors?.allowOrigins) ||
    !cors.allowOrigins.includes(origin) ||
    !cors.allowMethods?.includes('POST')
  )
    return false;
  const allowed = (cors.allowHeaders ?? [])
    .map((h) => h.toLowerCase())
    .filter((h) => ['authorization', 'content-type'].includes(h));
  if (preflight) {
    const requested = req.headers['access-control-request-headers']?.split(',') ?? [];
    if (
      req.headers['access-control-request-method'] !== 'POST' ||
      requested.some((h) => !allowed.includes(h.trim().toLowerCase()))
    )
      return false;
    res.setHeader('access-control-allow-methods', 'POST');
    res.setHeader('access-control-allow-headers', allowed.join(', '));
  }
  res.setHeader('access-control-allow-origin', origin);
  const exposed = ['X-Request-Id', 'Retry-After'].filter((h) => cors.exposeHeaders?.includes(h));
  if (exposed.length) res.setHeader('access-control-expose-headers', exposed.join(', '));
  return true;
}

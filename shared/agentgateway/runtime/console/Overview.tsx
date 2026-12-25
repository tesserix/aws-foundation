import { Usage } from './Usage';
import { lazy, Suspense, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Activity } from 'lucide-react';
import { requestJson } from '@/api/base';
import './platform.css';

const Inventory = lazy(() => import('./Inventory'));

export function Overview() {
  const [browse, setBrowse] = useState(false);
  const [input, setInput] = useState(1000);
  const [output, setOutput] = useState(250);
  const { data, error, isFetching, refetch } = useQuery({
    queryKey: ['overview'],
    queryFn: () => requestJson('/api/overview'),
    refetchInterval: 30000,
    retry: false,
  });
  if (error)
    return (
      <section role="alert">
        Live status unavailable. <button onClick={() => refetch()}>Retry</button>
      </section>
    );
  if (!data) return <p role="status">Checking gateway readiness…</p>;
  return (
    <div className="platform">
      <main>
        <div className="heading">
          <div>
            <small>PLATFORM / MUMBAI</small>
            <h1>Gateway overview</h1>
          </div>
          <button disabled={isFetching} onClick={() => refetch()}>
            <Activity size={16} />
            {isFetching ? 'Refreshing…' : 'Refresh'}
          </button>
        </div>
        <div className="health">
          <strong className={data.ready ? 'up' : 'down'}>
            {data.ready ? '● Ready' : '● Unavailable'}
          </strong>
          <span>Agentgateway v{data.version}</span>
          <span>Configuration {data.synced ? 'synced' : 'out of sync'}</span>
          <a href="https://aregistry.tesserix.app/">Agent Registry</a>
        </div>
        <details onToggle={e => setBrowse(e.currentTarget.open)}>
          <summary>Browse Bedrock and Vertex AI models</summary>
          {browse && <Suspense fallback={<p>Loading catalog…</p>}><Inventory routes={data.routes} /></Suspense>}
        </details>
        <Usage routes={data.routes} />
        <h2>Compare model costs</h2>
        <p>
          Estimated USD per request at standard Mumbai text rates. Actual billing depends on usage,
          caching and discounts.
        </p>
        <div className="health">
          <label>
            Input tokens{' '}
            <input
              type="number"
              min="0"
              step="1"
              value={input}
              onChange={(e) => setInput(Math.max(0, Math.floor(Number(e.target.value))))}
            />
          </label>
          <label>
            Output tokens including reasoning{' '}
            <input
              type="number"
              min="0"
              max="4096"
              step="1"
              value={output}
              onChange={(e) =>
                setOutput(Math.min(4096, Math.max(0, Math.floor(Number(e.target.value)))))
              }
            />
          </label>
        </div>
        <div className="routes">
          {data.routes.map((route) => (
            <article key={route.name}>
              <small>
                {route.region === 'asia-south1' ? 'Google Vertex AI' : 'Amazon Bedrock'} ·{' '}
                {route.region}
              </small>
              <h3>{route.name}</h3>
              <code>{route.model}</code>
              {route.usdPerMillion ? (
                <div>
                  <strong>
                    $
                    {(
                      (route.usdPerMillion.input * input + route.usdPerMillion.output * output) /
                      1000000
                    ).toFixed(7)}
                  </strong>{' '}
                  per request
                  <div>
                    ${route.usdPerMillion.input} input · ${route.usdPerMillion.output} output per 1M
                    tokens
                  </div>
                </div>
              ) : (
                <p>Price unavailable</p>
              )}
              <div className="counts">
                <span>
                  <b>{route.requests}</b>Requests
                </span>
                <span>
                  <b>{route.limited}</b>Rate limited
                </span>
                <span>
                  <b>{route.errors}</b>Other errors
                </span>
              </div>
            </article>
          ))}
        </div>
        <p>
          Counts cover this task ({data.instance}) since startup. Refreshes may reach the other
          replica.
        </p>
        <h2>Access and limits</h2>
        <article className="limits">
          <strong>POST /v1/chat/completions</strong>
          <p>Agents can set <code>model</code> to <code>auto</code> for a single
            request to Gemma 3 4B for short prompts, GPT-OSS 20B for general text,
            or Vertex AI for supported structured and multimedia requests.
            Client restrictions still apply.</p>
          <p>
            Machine clients need a Cognito access token with the agentgateway/invoke scope. The
            playground uses your Google session.
          </p>
          <div className="health">
            {data.limits.map((limit) => (
              <span key={limit.type}>
                {limit.maxTokens.toLocaleString()} {limit.type} per {limit.fillInterval}
              </span>
            ))}
            <span>Per client, per task</span>
          </div>
        </article>
      </main>
    </div>
  );
}

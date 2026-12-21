import { useQuery } from '@tanstack/react-query';
import { Activity } from 'lucide-react';
import { requestJson } from '@/api/base';
import './platform.css';

export function Overview() {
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
        <h2>Model routes</h2>
        <div className="routes">
          {data.routes.map((route) => (
            <article key={route.name}>
              <small>
                {route.name === 'vertex-chat' ? 'Google Vertex AI' : 'Amazon Bedrock'} · {route.region}
              </small>
              <h3>{route.name}</h3>
              <code>{route.model}</code>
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
          Counts cover this task ({data.instance}) since startup. Refreshes may reach the other replica.
        </p>
        <h2>Access and limits</h2>
        <article className="limits">
          <strong>POST /v1/chat/completions</strong>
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

import { createRoot } from 'react-dom/client';
import { useState } from 'react';
import { QueryClient, QueryClientProvider, useQuery } from '@tanstack/react-query';
import { Activity, ArrowUpRight, FlaskConical, LayoutDashboard, Moon, Sun } from 'lucide-react';
import { ThemeProvider, useTheme } from '@/theme';
import { PlaygroundPage } from '@/pages/Playground';
import { requestJson } from '@/api/base';
import mark from '@/assets/agw-icon.svg';
import '@fontsource/geist-sans/latin-400.css';
import '@fontsource/geist-sans/latin-500.css';
import '@fontsource/geist-sans/latin-600.css';
import '@fontsource/geist-sans/latin-700.css';
import '@/styles.css';
import './platform.css';

function Overview() {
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
    <>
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
        <span>Read only</span>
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
          Machine clients need a Cognito access token with the agentgateway/invoke scope. The playground
          uses your Google session.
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
    </>
  );
}
function Console() {
  const [testing, setTesting] = useState(false);
  const { theme, toggleTheme } = useTheme();
  return (
    <div className="platform">
      <nav>
        <div className="brand">
          <img src={mark} alt="" />
          agentgateway
        </div>
        <button aria-pressed={!testing} onClick={() => setTesting(false)}>
          <LayoutDashboard size={16} />
          Overview
        </button>
        <button aria-pressed={testing} onClick={() => setTesting(true)}>
          <FlaskConical size={16} />
          Playground
        </button>
        <a href="https://aregistry.tesserix.app/" target="_blank" rel="noreferrer">
          Registry <ArrowUpRight size={15} />
        </a>
        <button aria-label="Switch theme" onClick={toggleTheme}>
          {theme === 'light' ? <Moon size={17} /> : <Sun size={17} />}
        </button>
      </nav>
      <main>{testing ? <PlaygroundPage /> : <Overview />}</main>
    </div>
  );
}
const client = new QueryClient({ defaultOptions: { queries: { staleTime: 10000, retry: false } } });
createRoot(document.getElementById('root')!).render(
  <QueryClientProvider client={client}>
    <ThemeProvider>
      <Console />
    </ThemeProvider>
  </QueryClientProvider>,
);

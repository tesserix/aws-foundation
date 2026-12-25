import { useEffect, useMemo, useRef, useState } from 'react';
import { requestJson } from '@/api/base';
import tasks from './tasks.json';

type Route = { name: string; model: string; region: string };
type Model = { id:string; publisher:string; status:string; stage:string; actions:string[] };
type Listing = { rows?:Model[]; unavailable?:boolean };
type InventoryData = { bedrock:Listing; vertex:Listing };

export default function Inventory({ routes }: { routes: Route[] }) {
  const [data,setData] = useState<InventoryData>();
  const [loading,setLoading] = useState(false);
  const [error,setError] = useState(false);
  const active = useRef<AbortController | null>(null);
  useEffect(() => () => active.current?.abort(), []);
  async function load() {
    if (active.current) return;
    const request = new AbortController();
    active.current = request;
    setLoading(true);
    setError(false);
    setData(undefined);
    setLimit(20);
    setPublisher('');
    try {
      setData(await requestJson<InventoryData>('/api/inventory', {
        method:'POST', cache:'no-store', signal:request.signal,
      }));
    } catch {
      if (!request.signal.aborted) setError(true);
    } finally {
      active.current = null;
      setLoading(false);
    }
  }
  const catalog = useMemo(() => [
    ...(data?.bedrock.rows ?? []).map(row => ({ ...row, cloud: 'Bedrock' })),
    ...(data?.vertex.rows ?? []).map(row => ({ ...row, cloud: 'Vertex AI' })),
  ], [data]);
  const [query, setQuery] = useState('');
  const [cloud, setCloud] = useState('');
  const [publisher, setPublisher] = useState('');
  const publishers = useMemo(() => [...new Set(catalog.filter(row => !cloud || row.cloud === cloud).map(row => row.publisher))].sort(), [catalog,cloud]);
  const [task, setTask] = useState('');
  const [mode, setMode] = useState('');
  const [limit, setLimit] = useState(20);
  const indexed = useMemo(() => catalog.map(row => {
    const match = routes.find(route => row.cloud === 'Bedrock'
      ? route.region === 'ap-south-1' && (route.model === row.id || route.model === 'in.' + row.id)
      : route.region === 'asia-south1' && route.model === row.publisher + '/' + row.id);
    const search = [row.cloud,row.id,match?.name,row.publisher,row.status,row.stage,...row.actions].join(' ').toLowerCase();
    return { ...row, alias: match?.name, search };
  }), [catalog,routes]);
  const term = query.trim().toLowerCase();
  const rows = indexed.filter(row => (!cloud || row.cloud === cloud) &&
    (!publisher || row.publisher === publisher) &&
    (!task || tasks[task as keyof typeof tasks].includes(row.id)) &&
    (!mode || (mode === 'configured' ? row.alias : !row.alias)) &&
    row.search.includes(term));
  return <section className="inventory" aria-label="Provider catalog">
    <button onClick={load} disabled={loading}>{loading ? 'Fetching models…' : 'Fetch live catalog'}</button>
    <p>Fetches model metadata only. Results are discarded when you close this view.</p>
    {loading && <p role="status">Checking both providers. Large listings can take a few minutes.</p>}
    {error && <p role="alert">Could not load the catalog. Wait a minute before trying again.</p>}
    {data && <>
    <p>Amazon Bedrock · {data.bedrock.rows?.length ?? 'Unavailable'}<br />
      Google Vertex AI · {data.vertex.rows?.length ?? 'Unavailable'}</p>
    <p>Versions are grouped by model. Catalog entries require a configured route and provider access before use.</p>
    <div className="health">
      <input aria-label="Search models" type="search" placeholder="Model, publisher or action" value={query}
        onChange={e => { setQuery(e.target.value); setLimit(20); }} />
      <select aria-label="Cloud" value={cloud} onChange={e => { setCloud(e.target.value); setPublisher(''); setLimit(20); }}>
        <option value="">Both clouds</option><option>Bedrock</option><option>Vertex AI</option>
      </select>
      <select aria-label="Publisher" value={publisher} onChange={e => { setPublisher(e.target.value); setLimit(20); }}>
        <option value="">All publishers</option>
        {publishers.map(name => <option key={name}>{name}</option>)}
      </select>
      <select aria-label="Task" value={task} onChange={e => { setTask(e.target.value); setLimit(20); }}>
        <option value="">All tasks</option>
        {Object.keys(tasks).map(label => <option key={label}>{label}</option>)}
      </select>
      <select aria-label="Route status" value={mode} onChange={e => { setMode(e.target.value); setLimit(20); }}>
        <option value="">All models</option><option value="configured">Configured</option><option value="missing">No route</option>
      </select>
    </div>
    {task && <p>Suggested candidates for evaluation. Task filters do not grant access or confirm suitability.</p>}
    {['Radiology','Health & Life Sciences','Pathology'].includes(task) &&
      <p>Research candidates only. Clinical use requires a separate privacy and safety review.</p>}
    <p role="status">{rows.length} matching models</p>
    <div className="routes">{rows.slice(0, limit).map(row =>
      <article key={row.cloud + '/' + row.publisher + '/' + row.id}>
        <small>{row.cloud} · {row.publisher} · {row.stage}</small>
        <h3>{row.id}</h3>
        <div>{row.status}</div>
        <div>{row.actions.join(' · ')}</div>
        <strong>{row.alias ? 'Configured · ' + row.alias : 'No route'}</strong>
      </article>)}</div>
    {limit < rows.length && <button onClick={() => setLimit(limit + 20)}>Show more</button>}
    </>}
  </section>;
}

import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { analyticsSummary } from '@/api/logsApi';
import { summarizeUsage, usageRequest } from './usage.mjs';

const dollars = new Intl.NumberFormat('en-US', {style:'currency',currency:'USD',maximumFractionDigits:8});
const price = (value: number | null) => value === null ? 'Unavailable' : dollars.format(value);

export function Usage({routes}: {routes: {name:string; region:string; model:string}[]}) {
  const [hours,setHours] = useState(24);
  const summary = useQuery({
    queryKey:['gateway-usage',hours],
    queryFn: () => analyticsSummary(usageRequest(hours)),
    refetchInterval:60000,
    retry:1,
  });
  const totals = summary.data && summarizeUsage(summary.data.groups,routes);
  return <section className="usage" aria-label="Usage and cost">
    <div className="heading">
      <h2>Usage and cost</h2>
      <select aria-label="Usage period" value={hours} onChange={e => setHours(Number(e.target.value))}>
        <option value={1}>Last hour</option><option value={24}>Last 24 hours</option><option value={168}>Last 7 days</option>
      </select>
      <button disabled={summary.isFetching} onClick={() => summary.refetch()}>
        {summary.isFetching ? 'Updating…' : 'Refresh usage'}
      </button>
    </div>
    {summary.isError && <p role="alert">Usage refresh failed. {totals && 'Showing the last successful result.'}</p>}
    {totals && <>
      <p>Retained Solo requests across replicas · Updated {new Date(summary.dataUpdatedAt).toLocaleTimeString()}</p>
      {!totals.rows.length ? <p>No retained requests for this period.</p> : <>
        <div className="counts">
          <span><b>{totals.requests.toLocaleString()}</b>Requests</span>
          <span><b>{totals.errors.toLocaleString()}</b>Errors</span>
          <span><b>{totals.inputTokens.toLocaleString()}</b>Input tokens</span>
          <span><b>{totals.outputTokens.toLocaleString()}</b>Output tokens</span>
          <span><b>{price(totals.cost)}</b>Estimated USD</span>
        </div>
        {totals.unpriced > 0 && <p>{totals.unpriced.toLocaleString()} requests in groups without a recorded price are excluded from cost.</p>}
        <div className="usage-table">
          <table aria-label="Usage by provider and model">
            <thead><tr><th>Provider / model</th><th>Requests</th><th>Errors</th><th>Input tokens</th><th>Output tokens</th><th>Estimated USD</th></tr></thead>
            <tbody>{totals.rows.map(row => <tr key={JSON.stringify([row.provider,row.model,row.response])}>
              <td>{row.provider}<br /><strong>{row.model}</strong>
                {row.response && row.response !== row.model && <div>{row.response}</div>}</td>
              <td>{row.requests.toLocaleString()}</td><td>{row.errors.toLocaleString()}</td>
              <td>{row.inputTokens.toLocaleString()}</td><td>{row.outputTokens.toLocaleString()}</td>
              <td>{price(row.cost)}</td>
            </tr>)}</tbody>
          </table>
        </div>
        <p>Estimates use Solo’s recorded costs. Provider invoices may differ. Log retention can shorten this period.</p>
      </>}
    </>}
  </section>;
}

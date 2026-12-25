import { lazy, Suspense, useState } from 'react';
import { catalogRoutes } from './connections.mjs';
import './platform.css';

const Inventory = lazy(() => import('./Inventory'));

export function Catalog({ models }: { models: unknown[] }) {
  const [open, setOpen] = useState(false);
  return <details className="platform catalog" onToggle={event => setOpen(event.currentTarget.open)}>
    <summary>Browse Bedrock and Vertex AI models</summary>
    {open && <Suspense fallback={<p>Loading catalog…</p>}>
      <Inventory routes={catalogRoutes(models)} />
    </Suspense>}
  </details>;
}

// Adapt the pinned upstream playground to an ALB session. Fail on upstream drift.
import { readFileSync, writeFileSync } from 'node:fs';
const file = 'src/pages/Playground.tsx';
const original = readFileSync(file, 'utf8');
const updated = original
  .replace('llmPlaygroundEndpoint(config.data)', '{baseUrl: location.origin, sameOrigin: true}')
  .replace(
    /<div className="playground-control-row">\s*<FieldGroup label="Virtual API key">[\s\S]*?(?=\{mcpServerCount > 0 \?)/,
    '<small>Google session · Up to 1,024 output tokens per test</small>',
  );
if (
  updated.includes('Virtual API key') ||
  !updated.includes('Google session') ||
  !updated.includes('baseUrl: location.origin')
)
  throw Error('Check the upstream playground integration');
writeFileSync(file, updated);
// The provider restores the theme after load. No inline script is permitted by CSP.
const html = readFileSync('index.html', 'utf8');
writeFileSync('index.html', html.replace(/<script>[\s\S]*?<\/script>/, ''));

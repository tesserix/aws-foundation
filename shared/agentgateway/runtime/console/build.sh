set -eu
cp /overlay/Usage.tsx /overlay/usage.mjs /overlay/Catalog.tsx /overlay/connections.mjs /overlay/Overview.tsx /overlay/Inventory.tsx /overlay/bedrock.json /overlay/vertex.json /overlay/tasks.json /overlay/platform.css src/
cp /overlay/playgroundApi.ts src/api/
node /overlay/adapt.mjs
node scripts/generate-schema.mjs
cp /overlay/compile-validators.mjs /overlay/validators.test.mjs /overlay/config.fixture.json ./
node compile-validators.mjs
node --disallow-code-generation-from-strings validators.test.mjs
VITE_ROUTER_BASE_PATH=/ VITE_AGENTGATEWAY_API=/console pnpm exec vite build --base=/console/
cp ../LICENSE dist/LICENSE

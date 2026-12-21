set -eu
cp /overlay/Overview.tsx /overlay/platform.css src/
cp /overlay/playgroundApi.ts src/api/
node /overlay/adapt.mjs
node scripts/generate-schema.mjs
VITE_ROUTER_BASE_PATH=/ VITE_AGENTGATEWAY_API=/console pnpm exec vite build --base=/console/
cp ../LICENSE dist/LICENSE

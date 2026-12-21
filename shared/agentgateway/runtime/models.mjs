import routes from './models.json' with { type: 'json' };

export const aliases = Object.keys(routes);
const models = Object.values(routes);
export const bedrockModels = models.filter((m) => m.region === 'ap-south-1').map((m) => m.model);
export const vertexModels = models.filter((m) => m.region === 'asia-south1').map((m) => m.model);

// Price the actual upstream model. Operators can edit the model behind an alias.
export function pricing(provider, model) {
  const region =
    provider === 'bedrock' ? 'ap-south-1' : provider === 'openai' ? 'asia-south1' : null;
  const match = models.find((m) => m.region === region && m.model === model);
  return { region, usdPerMillion: match ? { input: match.input, output: match.output } : null };
}

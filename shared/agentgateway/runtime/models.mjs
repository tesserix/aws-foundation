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

export const marketingProfiles = Object.freeze({
  'mothersden-claude': 'in.anthropic.claude-haiku-5-5',
  'mothersden-openai': 'in.openai.gpt-5.6-terra',
});

// Never include these in aliases or in console-editable provider models.
export const cameraProfiles = Object.freeze({
  'pawsense-india-sonnet-56': 'in.anthropic.claude-sonnet-5-6',
  'pawsense-india-claude': 'in.anthropic.claude-haiku-5-5',
  'roamie-india-claude': 'in.anthropic.claude-haiku-5-5',
  'roamie-india-openai': 'in.openai.gpt-5.6-terra',
});

// Choose a single approved alias before the existing actor and model checks.
// No model classification request, discovery call, or automatic paid failover.
export function agentRoute(body) {
  if (body.response_format !== undefined || body.messages.some(m => Array.isArray(m?.content)))
    return 'vertex-chat';
  const message = body.messages[0];
  const simple = !body.stream && body.messages.length === 1 && message?.role === 'user' &&
    typeof message.content === 'string' && Buffer.byteLength(message.content) <= 2048 &&
    body.max_tokens <= 512;
  return simple ? 'bedrock-gemma-4b' : 'bedrock-chat';
}

// Machine bearer tokens never enter the browser. ALB supplies the Cognito access token.
import { requestApi } from './base';

export async function sendChatCompletion({ model, messages }) {
  const response = await requestApi('/chat', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ model, messages, max_tokens: 1024, stream: false }),
  });
  if (!response.ok) {
    throw Error(
      response.status === 429
        ? 'Rate limit reached. Try again in a minute.'
        : 'Could not complete the request (HTTP ' + response.status + ').',
    );
  }
  return response.json();
}
export async function sendMcpJsonRpc() {
  throw Error('MCP is disabled on this gateway.');
}

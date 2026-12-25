import {test} from 'node:test';
import assert from 'node:assert/strict';
import { connections } from './console/connections.mjs';

test('inline gateway providers are separate from shared provider credentials', () => {
  const rows = connections([
    {provider:'bedrock',params:{awsRegion:'ap-south-1',model:'first'},auth:{aws:{}}},
    {provider:'bedrock',params:{awsRegion:'ap-south-1',model:'second'}},
    {provider:'openai',params:{baseUrl:'http://127.0.0.1:8081/v1',model:'google/gemini'}},
    {provider:'openai',params:{baseUrl:'https://example.com'},auth:{token:'secret'}},
    {provider:'shared'},
  ]);
  assert.deepEqual(rows,[['Amazon Bedrock',2],['Google Vertex AI',1]]);
  assert.deepEqual(connections([]),[]);
});

test('catalog on Models and Providers maps inline resources without passing credentials to the inventory', async () => {
  const { catalogRoutes } = await import('./console/connections.mjs');
  const routes = catalogRoutes([
    {name:'chat', provider:'bedrock', params:{awsRegion:'ap-south-1', model:'in.example'}, auth:{aws:{}}},
    {name:'flash', provider:'openai', params:{baseUrl:'http://127.0.0.1:8081/v1', model:'google/gemini'}, auth:{token:'private'}},
    {name:'other', provider:'openai', params:{baseUrl:'https://example.com', model:'google/gemini'}},
    {name:'remote', provider:'bedrock', params:{awsRegion:'us-east-1', model:'in.example'}},
    {name:'shared', provider:'shared'},
  ]);
  assert.deepEqual(routes, [
    {name:'chat', region:'ap-south-1', model:'in.example'},
    {name:'flash', region:'asia-south1', model:'google/gemini'},
  ]);
});

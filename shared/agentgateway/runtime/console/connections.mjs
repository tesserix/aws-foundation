export function catalogRoutes(models) {
  const routes = [];
  for (const model of models) {
    const params = model?.params;
    if (!params?.model) continue;
    if (model.provider === 'bedrock' && params.awsRegion === 'ap-south-1')
      routes.push({name:model.name, region:'ap-south-1', model:params.model});
    if (model.provider === 'openai' && params.baseUrl === 'http://127.0.0.1:8081/v1')
      routes.push({name:model.name, region:'asia-south1', model:params.model});
  }
  return routes;
}

export function connections(models) {
  const routes = catalogRoutes(models);
  return [
    ['Amazon Bedrock', routes.filter(row => row.region === 'ap-south-1').length],
    ['Google Vertex AI', routes.filter(row => row.region === 'asia-south1').length],
  ].filter(([,count]) => count);
}

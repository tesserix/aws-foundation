export function connections(models) {
  const bedrock = models.filter(model => model?.provider === 'bedrock' &&
    model.params?.awsRegion === 'ap-south-1' && model.params?.model);
  const vertex = models.filter(model => model?.provider === 'openai' &&
    model.params?.baseUrl === 'http://127.0.0.1:8081/v1' && model.params?.model);
  return [['Amazon Bedrock',bedrock.length],['Google Vertex AI',vertex.length]].filter(([,count]) => count);
}

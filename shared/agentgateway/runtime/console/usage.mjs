export function usageRequest(hours, now = Date.now()) {
  return {
    timeRange: { from: new Date(now - hours * 3600000).toISOString(), to: new Date(now).toISOString() },
    groupBy: ['provider','requestModel','responseModel'].map(field => ({field})),
    bucketCount: 24,
  };
}

export function summarizeUsage(groups, routes) {
  const total = {requests:0, errors:0, inputTokens:0, outputTokens:0, cost:null, unpriced:0, rows:[]};
  for (const {group, requests, errors, inputTokens, outputTokens, cost} of groups) {
    const model = group.requestModel || group.responseModel || 'Unknown model';
    const route = routes.find(r => r.name === model || r.model === model || (r.model && r.model === group.responseModel));
    const provider = group.provider === 'bedrock' || route?.region === 'ap-south-1'
      ? 'Amazon Bedrock' : route?.region === 'asia-south1' ? 'Google Vertex AI' : group.provider || 'Unknown provider';
    const priced = Number.isFinite(cost) && cost >= 0;
    if (priced) total.cost = (total.cost ?? 0) + cost;
    else total.unpriced += requests;
    total.requests += requests;
    total.errors += errors;
    total.inputTokens += inputTokens;
    total.outputTokens += outputTokens;
    total.rows.push({model,provider,response:group.responseModel,requests,errors,inputTokens,outputTokens,
      cost:priced ? cost : null});
  }
  total.rows.sort((a,b) => b.requests - a.requests);
  return total;
}

import { defaultProvider } from '@aws-sdk/credential-provider-node';
import { SignatureV4 } from '@smithy/signature-v4';
import { Sha256 } from '@smithy/core/checksum';
import { discoverBedrock, discoverVertex, validate } from './discovery.mjs';

const region = 'ap-south-1';
const hostname = 'bedrock.ap-south-1.amazonaws.com';

async function json(response) {
  if (!response.ok) {
    await response.body?.cancel();
    throw Object.assign(Error('Discovery failed'), {status:response.status});
  }
  return response.json();
}

export async function liveCatalog(token, signal, send = fetch) {
  const signer = new SignatureV4({credentials:defaultProvider(),region,service:'bedrock',sha256:Sha256});
  const bedrock = discoverBedrock(async (path,query) => {
    const {headers} = await signer.sign({
      protocol:'https:',hostname,path,query,method:'GET',headers:{host:hostname},
    });
    const url = new URL('https://' + hostname + path);
    url.search = new URLSearchParams(query).toString();
    return json(await send(url,{headers,redirect:'error',signal:AbortSignal.any([signal,AbortSignal.timeout(15000)])}));
  });
  const vertex = discoverVertex(async url => {
    signal.throwIfAborted();
    return json(await send(url,{
      headers:{authorization:'Bearer ' + await token()},redirect:'error',
      signal:AbortSignal.any([signal,AbortSignal.timeout(45000)]),
    }));
  });
  const [aws, google] = await Promise.allSettled([bedrock.then(validate), vertex.then(validate)]);
  const result = source => source.status === 'fulfilled' ? {rows:source.value} : {unavailable:true};
  return {bedrock:result(aws),vertex:result(google)};
}

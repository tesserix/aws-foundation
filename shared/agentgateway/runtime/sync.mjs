import bedrock from './console/bedrock.json' with { type: 'json' };
import vertex from './console/vertex.json' with { type: 'json' };
import { defaultProvider } from '@aws-sdk/credential-provider-node';
import { SignatureV4 } from '@smithy/signature-v4';
import { Sha256 } from '@smithy/core/checksum';
import { discoverBedrock, discoverVertex, refresh } from './discovery.mjs';

const region = 'ap-south-1';
const bucket = 'tesserix-solo-catalog-916521377677';
const credentials = defaultProvider();
export const inventory = {};

async function aws(service, path, query, headers = {}, body) {
  const hostname = (service === 's3' ? bucket + '.s3' : 'bedrock') + '.' + region + '.amazonaws.com';
  const signer = new SignatureV4({credentials,region,service,sha256:Sha256});
  if (service === 's3') headers['x-amz-expected-bucket-owner'] = '916521377677';
  const method = body ? 'PUT' : 'GET';
  const request = await signer.sign({
    protocol:'https:',hostname,path,query,method,headers:{host:hostname,...headers},body,
  });
  const url = new URL('https://' + hostname + path);
  url.search = new URLSearchParams(query).toString();
  return fetch(url,{method,headers:request.headers,body,redirect:'error',signal:AbortSignal.timeout(15000)});
}

async function json(response) {
  if (!response.ok) {
    await response.body?.cancel();
    throw Object.assign(Error('Discovery HTTP ' + response.status), {status:response.status});
  }
  return response.json();
}

function storage(cloud) {
  const path = '/inventory/v1/' + cloud + '.json';
  return {
    async read() {
      const response = await aws('s3',path,{});
      if (response.status === 404) {
        await response.body?.cancel();
        return {};
      }
      return {snapshot:await json(response),etag:response.headers.get('etag')};
    },
    async write(snapshot,etag) {
      const condition = etag ? {'if-match':etag} : {'if-none-match':'*'};
      const response = await aws('s3',path,{},{
        ...condition,'content-type':'application/json','x-amz-server-side-encryption':'AES256',
      },JSON.stringify(snapshot));
      await response.body?.cancel();
      if (!response.ok) throw Error('Catalog persistence failed');
    },
  };
}

export function startSync(token) {
  const sources = {
    bedrock: () => discoverBedrock(async (path,query) => json(await aws('bedrock',path,query))),
    vertex: () => discoverVertex(async url => json(await fetch(url,{
      headers:{authorization:'Bearer ' + await token()},
      redirect:'error',signal:AbortSignal.timeout(45000),
    }))),
  };
  for (const [cloud,discover] of Object.entries(sources)) {
    async function poll() {
      try {
        inventory[cloud] = await refresh(storage(cloud), discover, Date.now(),
          cloud === 'bedrock' ? bedrock : vertex,
          cloud === 'bedrock' ? row => row.id : undefined);
      } catch {
        inventory[cloud] = {...inventory[cloud],stale:true};
      }
      const {stale,rows,updated} = inventory[cloud];
      console.log(JSON.stringify({operation:'catalog-sync',cloud,stale:Boolean(stale),count:rows?.length ?? 0,updated}));
      setTimeout(poll, 15 * 60 * 1000 + Math.random() * 30000).unref();
    }
    void poll();
  }
}

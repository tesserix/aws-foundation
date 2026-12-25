import { test } from 'node:test';
import assert from 'node:assert/strict';
import template from '../solo/inventory.cfn.json' with {type:'json'};

test('Mumbai inventory is private, versioned and scoped to two snapshot writes', () => {
  const {Inventory, Sync} = template.Resources;
  assert.equal(Object.keys(template.Resources).length,2);
  assert.equal(Inventory.DeletionPolicy,'Retain');
  assert.equal(Inventory.Properties.VersioningConfiguration.Status,'Enabled');
  assert.deepEqual(Inventory.Properties.PublicAccessBlockConfiguration,{
    BlockPublicAcls:true,BlockPublicPolicy:true,IgnorePublicAcls:true,RestrictPublicBuckets:true,
  });
  assert.deepEqual(Sync.Properties.Roles,['agentgateway-platform-vertex']);
  const rules = Sync.Properties.PolicyDocument.Statement;
  assert.deepEqual(rules.map(s=>s.Action),[
    ['bedrock:ListFoundationModels','bedrock:ListInferenceProfiles'],
    ['s3:ListBucket'],['s3:GetObject','s3:PutObject'],
  ]);
  assert.equal(rules[0].Condition.StringEquals['aws:RequestedRegion'],'ap-south-1');
  assert.deepEqual(rules[2].Resource.map(r=>r['Fn::Sub']),[
    '${Inventory.Arn}/inventory/v1/bedrock.json','${Inventory.Arn}/inventory/v1/vertex.json',
  ]);
});

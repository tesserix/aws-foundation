import assert from 'node:assert/strict';
import test from 'node:test';
import { verifyLegacyNetwork } from './legacy-network-plan.mjs';
const inventory = () => ({
  account:'737498657979',vpc:{VpcId:'vpc-00fc458c02b82ce74',CidrBlock:'10.20.0.0/16'},
  target:{DbiResourceId:'db-3JVMXNZ43HN2PRVLUOVJWQSAQU',DBInstanceStatus:'available',DBSubnetGroup:{VpcId:'vpc-0bdd0f13b1cb22fdd'}},
  databases:[],functions:[],instances:[{InstanceId:'i-0eb7b9ea218e7610a',State:{Name:'running'}}],
  subnets:[{SubnetId:'subnet-old',VpcId:'vpc-00fc458c02b82ce74'}],
  groups:[{GroupId:'sg-old',VpcId:'vpc-00fc458c02b82ce74'}],
  asgs:[{AutoScalingGroupName:'development-nat-test',VPCZoneIdentifier:'subnet-old'}],
});
test('accepts only the retired VPC with the exact new RDS available', () => {
  assert.doesNotThrow(()=>verifyLegacyNetwork(inventory()));
  for (const override of [{account:'838547582458'},{vpc:{VpcId:'vpc-0bdd0f13b1cb22fdd',CidrBlock:'10.40.0.0/16'}},
    {target:{...inventory().target,DbiResourceId:'another-db'}}]) assert.throws(()=>verifyLegacyNetwork({...inventory(),...override}));
});
test('refuses a live application, another instance, or an ASG spanning another network', () => {
  for (const override of [
    {databases:[{DBSubnetGroup:{VpcId:'vpc-00fc458c02b82ce74'}}]},
    {functions:[{VpcConfig:{VpcId:'vpc-00fc458c02b82ce74'}}]},
    {instances:[{InstanceId:'i-another',State:{Name:'running'}}]},
    {asgs:[{AutoScalingGroupName:'development-nat-test',VPCZoneIdentifier:'subnet-old,subnet-new'}]},
    {groups:[{GroupId:'sg-new',VpcId:'vpc-0bdd0f13b1cb22fdd'}]},
  ]) assert.throws(()=>verifyLegacyNetwork({...inventory(),...override}));
});

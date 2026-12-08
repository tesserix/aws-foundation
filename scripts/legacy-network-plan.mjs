import assert from 'node:assert/strict';
export const oldVpc = 'vpc-00fc458c02b82ce74';
export const oldNat = 'i-0eb7b9ea218e7610a';
export function verifyLegacyNetwork(i) {
  assert.equal(i.account,'737498657979');
  assert.equal(i.vpc.VpcId,oldVpc);assert.equal(i.vpc.CidrBlock,'10.20.0.0/16');
  assert.equal(i.target.DbiResourceId,'db-3JVMXNZ43HN2PRVLUOVJWQSAQU');
  assert.equal(i.target.DBInstanceStatus,'available');assert.equal(i.target.DBSubnetGroup.VpcId,'vpc-0bdd0f13b1cb22fdd');
  assert(!i.databases.some(d=>d.DBSubnetGroup.VpcId===oldVpc),'A database still uses the old VPC');
  assert(!i.functions.some(f=>f.VpcConfig?.VpcId===oldVpc),'A Lambda version still uses the old VPC');
  assert(i.instances.every(n=>n.InstanceId===oldNat || n.State.Name==='terminated'),'Unexpected instance in the old VPC');
  assert(i.subnets.every(s=>s.VpcId===oldVpc));assert(i.groups.every(s=>s.VpcId===oldVpc));
  const subnets = new Set(i.subnets.map(s=>s.SubnetId));
  assert(i.asgs.every(g=>g.AutoScalingGroupName.startsWith('development-nat') && g.VPCZoneIdentifier.split(',').every(s=>subnets.has(s))),'Unexpected autoscaling ownership');
}

import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdirSync,mkdtempSync,writeFileSync,rmSync,existsSync,readFileSync} from 'node:fs';
import {homedir,tmpdir} from 'node:os';
import {join} from 'node:path';
import {oldVpc,oldNat,verifyLegacyNetwork} from './legacy-network-plan.mjs';

const directory = join(homedir(),'.local/state/tesserix-parallel-dev/2026-12-08/network-retirement');
mkdirSync(directory,{recursive:true,mode:0o700});
function aws(args,input,missing=[]) {
  const temporary = input ? mkdtempSync(join(tmpdir(),'legacy-network-')) : undefined;
  try {
    if (temporary) {
      const file=join(temporary,'request.json');writeFileSync(file,JSON.stringify(input),{mode:0o600});
      args=[...args,'--cli-input-json',`file://${file}`];
    }
    const r=spawnSync('aws',[...args,'--profile','tesserix-development','--region','ap-south-1','--output','json'],{encoding:'utf8',maxBuffer:32*1024*1024});
    if(r.status!==0) {
      const code=r.stderr.match(/An error occurred \(([^)]+)\)/)?.[1] ?? 'CLIError';
      if(missing.includes(code))return {};
      throw new Error(`AWS ${args[0]} ${args[1]} failed: ${code}; private request/output suppressed`);
    }
    return r.stdout.trim()?JSON.parse(r.stdout):{};
  } finally {if(temporary)rmSync(temporary,{recursive:true,force:true});}
}
const save=(name,value)=>writeFileSync(join(directory,name),JSON.stringify(value,null,2),{mode:0o600});
const filters=['--filters',`Name=vpc-id,Values=${oldVpc}`];
const identity=aws(['sts','get-caller-identity']);assert.equal(identity.Account,'737498657979');
const vpcs=aws(['ec2','describe-vpcs',...filters]).Vpcs;
if(!vpcs.length){console.log('Legacy VPC is already absent');process.exit(0);}
const subnets=aws(['ec2','describe-subnets',...filters]).Subnets;
const subnetIds=new Set(subnets.map(s=>s.SubnetId));
const asgs=aws(['autoscaling','describe-auto-scaling-groups']).AutoScalingGroups.filter(g=>g.VPCZoneIdentifier?.split(',').some(s=>subnetIds.has(s)));
const instances=aws(['ec2','describe-instances',...filters]).Reservations.flatMap(r=>r.Instances);
const inventory={account:identity.Account,vpc:vpcs[0],
 target:aws(['rds','describe-db-instances','--db-instance-identifier','development-shared-postgres']).DBInstances[0],
 databases:aws(['rds','describe-db-instances']).DBInstances,
 functions:aws(['lambda','list-functions','--function-version','ALL']).Functions.map(f=>({FunctionName:f.FunctionName,Version:f.Version,VpcConfig:f.VpcConfig})),
 subnets,asgs,instances,groups:aws(['ec2','describe-security-groups',...filters]).SecurityGroups,
 interfaces:aws(['ec2','describe-network-interfaces',...filters]).NetworkInterfaces,
 routes:aws(['ec2','describe-route-tables',...filters]).RouteTables,
 acls:aws(['ec2','describe-network-acls',...filters]).NetworkAcls,
 endpoints:aws(['ec2','describe-vpc-endpoints',...filters]).VpcEndpoints,
 gateways:aws(['ec2','describe-internet-gateways','--filters',`Name=attachment.vpc-id,Values=${oldVpc}`]).InternetGateways,
};
verifyLegacyNetwork(inventory);
const templateIds=[...new Set(asgs.map(g=>g.LaunchTemplate?.LaunchTemplateId ?? g.MixedInstancesPolicy?.LaunchTemplate?.LaunchTemplateSpecification?.LaunchTemplateId).filter(Boolean))];
inventory.templates=templateIds.flatMap(id=>aws(['ec2','describe-launch-template-versions','--launch-template-id',id]).LaunchTemplateVersions);
const profileNames=[...new Set(instances.map(i=>i.IamInstanceProfile?.Arn?.split('/').at(-1)).filter(Boolean))];
inventory.profiles=profileNames.map(name=>aws(['iam','get-instance-profile','--instance-profile-name',name],undefined,['NoSuchEntity']).InstanceProfile).filter(Boolean);
const interfaceIds=new Set(inventory.interfaces.map(i=>i.NetworkInterfaceId));
inventory.addresses=aws(['ec2','describe-addresses']).Addresses.filter(a=>interfaceIds.has(a.NetworkInterfaceId));
inventory.volumes=aws(['ec2','describe-volumes','--filters',`Name=attachment.instance-id,Values=${oldNat}`]).Volumes;
inventory.roles=[];
for(const profile of inventory.profiles) {
 assert(profile.InstanceProfileName.startsWith('development-nat'));
 for(const role of profile.Roles) {
  assert(role.RoleName.startsWith('development-nat'));
  inventory.roles.push({role,
   inline:aws(['iam','list-role-policies','--role-name',role.RoleName]).PolicyNames.map(name=>aws(['iam','get-role-policy','--role-name',role.RoleName,'--policy-name',name])),
   managed:aws(['iam','list-attached-role-policies','--role-name',role.RoleName]).AttachedPolicies});
 }
}
inventory.namespaces=aws(['servicediscovery','list-namespaces']).Namespaces.filter(n=>n.Type==='DNS_PRIVATE').map(n=>({namespace:n,zone:aws(['route53','get-hosted-zone','--id',n.Properties.DnsProperties.HostedZoneId])})).filter(n=>n.zone.VPCs?.some(v=>v.VPCId===oldVpc));
assert(inventory.namespaces.every(n=>n.namespace.Name==='mark8ly.internal'),'Unexpected private namespace in the old VPC');
if(!existsSync(join(directory,'namespaces-before.json')))save('namespaces-before.json',inventory.namespaces);
const capture=join(directory,'before.json');if(!existsSync(capture))save('before.json',inventory);
console.log(JSON.stringify({account:identity.Account,principal:identity.Arn,region:'ap-south-1',target:oldVpc,subnets:subnets.length,asgs:asgs.map(g=>g.AutoScalingGroupName),capture}));
if(process.argv[2]!=='--apply')process.exit(0);

for(const entry of inventory.namespaces) {
 const ns=entry.namespace;
 const services=aws(['servicediscovery','list-services','--filters',`Name=NAMESPACE_ID,Values=${ns.Id},Condition=EQ`]).Services;
 for(const service of services) {
  assert.equal(aws(['servicediscovery','list-instances','--service-id',service.Id]).Instances.length,0,'Old namespace still has active instances');
  aws(['servicediscovery','delete-service','--id',service.Id]);
 }
 const operation=aws(['servicediscovery','delete-namespace','--id',ns.Id]).OperationId;
 for(let attempt=0;attempt<60;attempt++) {
  const state=aws(['servicediscovery','get-operation','--operation-id',operation]).Operation.Status;
  if(state==='SUCCESS')break;
  assert.notEqual(state,'FAIL','Private namespace deletion failed');
  assert(attempt<59,'Private namespace deletion timed out');
  await new Promise(resolve=>setTimeout(resolve,3000));
 }
}
for(const g of asgs)aws(['autoscaling','delete-auto-scaling-group','--auto-scaling-group-name',g.AutoScalingGroupName,'--force-delete']);
if(instances.some(i=>i.InstanceId===oldNat && i.State.Name!=='terminated'))aws(['ec2','wait','instance-terminated','--instance-ids',oldNat]);
console.log('Legacy NAT autoscaling group and instance retired');
for(const volume of inventory.volumes) {
 const current=aws(['ec2','describe-volumes','--volume-ids',volume.VolumeId],undefined,['InvalidVolume.NotFound']).Volumes?.[0];
 if(current) {
  assert.equal(current.State,'available');assert.equal(current.Attachments.length,0);
  aws(['ec2','delete-volume','--volume-id',current.VolumeId]);
 }
}

for(const id of templateIds)aws(['ec2','delete-launch-template','--launch-template-id',id],undefined,['InvalidLaunchTemplateId.NotFound']);
for(const profile of inventory.profiles) {
 for(const role of profile.Roles)aws(['iam','remove-role-from-instance-profile','--instance-profile-name',profile.InstanceProfileName,'--role-name',role.RoleName],undefined,['NoSuchEntity']);
 aws(['iam','delete-instance-profile','--instance-profile-name',profile.InstanceProfileName],undefined,['NoSuchEntity']);
}
for(const entry of inventory.roles) {
 for(const p of entry.inline)aws(['iam','delete-role-policy','--role-name',entry.role.RoleName,'--policy-name',p.PolicyName],undefined,['NoSuchEntity']);
 for(const p of entry.managed)aws(['iam','detach-role-policy','--role-name',entry.role.RoleName,'--policy-arn',p.PolicyArn],undefined,['NoSuchEntity']);
 aws(['iam','delete-role','--role-name',entry.role.RoleName],undefined,['NoSuchEntity']);
}
for(const endpoint of inventory.endpoints)aws(['ec2','delete-vpc-endpoints','--vpc-endpoint-ids',endpoint.VpcEndpointId]);
for(const address of inventory.addresses) {
 if(address.AssociationId)aws(['ec2','disassociate-address','--association-id',address.AssociationId],undefined,['InvalidAssociationID.NotFound']);
 aws(['ec2','release-address','--allocation-id',address.AllocationId],undefined,['InvalidAllocationID.NotFound']);
}
for(const eni of aws(['ec2','describe-network-interfaces',...filters]).NetworkInterfaces) {
 assert.equal(eni.Status,'available',`Interface ${eni.NetworkInterfaceId} is still in use`);
 assert.equal(eni.RequesterManaged,false,`Interface ${eni.NetworkInterfaceId} is service-managed`);
 aws(['ec2','delete-network-interface','--network-interface-id',eni.NetworkInterfaceId]);
}
for(const g of inventory.groups) {
 if(g.GroupName==='default')continue;
 const rules=aws(['ec2','describe-security-group-rules','--filters',`Name=group-id,Values=${g.GroupId}`]).SecurityGroupRules;
 for(const egress of [false,true]) {
  const ids=rules.filter(r=>r.IsEgress===egress).map(r=>r.SecurityGroupRuleId);
  if(ids.length)aws(['ec2',egress?'revoke-security-group-egress':'revoke-security-group-ingress','--group-id',g.GroupId,'--security-group-rule-ids',...ids]);
 }
}
for(const g of inventory.groups)if(g.GroupName!=='default')aws(['ec2','delete-security-group','--group-id',g.GroupId]);
for(const table of inventory.routes)for(const a of table.Associations ?? [])if(!a.Main)aws(['ec2','disassociate-route-table','--association-id',a.RouteTableAssociationId]);
for(const subnet of subnets)aws(['ec2','delete-subnet','--subnet-id',subnet.SubnetId]);
for(const table of inventory.routes)if(!(table.Associations ?? []).some(a=>a.Main))aws(['ec2','delete-route-table','--route-table-id',table.RouteTableId]);
for(const acl of inventory.acls)if(!acl.IsDefault)aws(['ec2','delete-network-acl','--network-acl-id',acl.NetworkAclId]);
for(const gateway of inventory.gateways) {
 aws(['ec2','detach-internet-gateway','--internet-gateway-id',gateway.InternetGatewayId,'--vpc-id',oldVpc]);
 aws(['ec2','delete-internet-gateway','--internet-gateway-id',gateway.InternetGatewayId]);
}
aws(['ec2','delete-vpc','--vpc-id',oldVpc]);
save('completed.json',{time:new Date().toISOString(),account:identity.Account,vpc:oldVpc});
console.log('Legacy VPC, NAT, network interfaces, security groups, subnets, routes and internet gateway removed');

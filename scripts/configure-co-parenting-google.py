#!/usr/bin/env python3
"""Configure the IdP from Secrets Manager without placing its secret in Terraform state."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path
import os

parser=argparse.ArgumentParser()
parser.add_argument('--pool',required=True)
parser.add_argument('--secret',required=True)
parser.add_argument('--version',required=True)
args=parser.parse_args()
def aws(service,operation,payload=None):
    command=['aws',service,operation,'--region','ap-south-1','--output','json']
    with tempfile.TemporaryDirectory(prefix='co-parenting-aws-request-') as directory:
        if payload is not None:
            request=Path(directory)/'request.json'
            request.write_text(json.dumps(payload))
            os.chmod(request,0o600)
            command+=['--cli-input-json','file://'+str(request)]
        result=subprocess.run(command,capture_output=True)
    if result.returncode:return None
    return json.loads(result.stdout or '{}')
identity=aws('sts','get-caller-identity')
if not identity or identity.get('Account')!='737498657979':raise SystemExit('Development account mismatch')
pool=aws('cognito-idp','describe-user-pool',{'UserPoolId':args.pool})
if not pool or pool['UserPool'].get('Name')!='co-parenting-development':raise SystemExit('Unexpected user pool')
secret=aws('secretsmanager','get-secret-value',{'SecretId':args.secret,'VersionId':args.version})
if not secret:raise SystemExit('Google credential is unavailable')
try:credential=json.loads(secret['SecretString'])['web']
except Exception:raise SystemExit('Invalid Google credential envelope')
callback='https://co-parenting-dev-737498657979.auth.ap-south-1.amazoncognito.com/oauth2/idpresponse'
if credential.get('project_id')!='co-parenting-517401' or callback not in credential.get('redirect_uris',[]) or not credential.get('client_secret'):raise SystemExit('Google project or callback mismatch')
payload={'UserPoolId':args.pool,'ProviderName':'Google','ProviderDetails':{'client_id':credential['client_id'],'client_secret':credential['client_secret'],'authorize_scopes':'openid email profile'},'AttributeMapping':{'email':'email','email_verified':'email_verified','name':'name','picture':'picture'}}
existing=aws('cognito-idp','describe-identity-provider',{'UserPoolId':args.pool,'ProviderName':'Google'})
operation='update-identity-provider' if existing else 'create-identity-provider'
if not existing:payload['ProviderType']='Google'
if aws('cognito-idp',operation,payload) is None:raise SystemExit('Google provider setup failed; credentials were not logged')
print('Google provider configured from Secrets Manager; secret values never entered Terraform inputs or output.')

import secrets
for email in ['samyak.rout@gmail.com','ranjeetSinghKushwaha07@gmail.com']:
    user=aws('cognito-idp','admin-get-user',{'UserPoolId':args.pool,'Username':email})
    if not user:raise SystemExit('Expected developer destination user missing')
    if user.get('UserStatus')=='FORCE_CHANGE_PASSWORD':
        if aws('cognito-idp','admin-set-user-password',{'UserPoolId':args.pool,'Username':email,'Password':'Aa9!'+secrets.token_hex(32),'Permanent':True}) is None:raise SystemExit('New Google linking destination could not be initialized')
print('Existing developer subjects prepared for Google linking; native password sign-in is disabled by client configuration.')

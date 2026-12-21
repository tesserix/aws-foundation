const { test } = require('node:test');
const assert = require('node:assert/strict');
process.env.ALLOWED = 'one@example.org,two@example.org';
const { handler } = require('./access.cjs');
const event = (triggerSource, attrs={}) => ({
  triggerSource, userName:'Google_123',
  request:{userAttributes:{email:'one@example.org',email_verified:'true',
    identities:JSON.stringify([{providerName:'Google',userId:'123'}]), ...attrs}},response:{}
});
for(const trigger of ['PreSignUp_ExternalProvider','TokenGeneration_HostedAuth','TokenGeneration_RefreshTokens']){
 test(trigger+' accepts only two verified Google identities',async()=>{
   for (const email of ['one@example.org','Two@example.org']) await handler(event(trigger,{email}));
   for (const attrs of [{email:'different@example.org'},{email:'one+alias@example.org'},{email_verified:'false'},{email_verified:undefined}]) await assert.rejects(handler(event(trigger,attrs)));
   await assert.rejects(handler({...event(trigger),userName:'local_user'}));
   if(!trigger.startsWith('Pre')) {
     for (const identities of ['[]','[{"providerName":"Other"}]','[{"providerName":"Google","userId":"456"}]']) await assert.rejects(handler(event(trigger,{identities})));
   }
 });
}
test('password and administrative signup are blocked',async()=>{
 for (const t of ['PreSignUp_SignUp','PreSignUp_AdminCreateUser','TokenGeneration_Authentication']) await assert.rejects(handler(event(t)));
});

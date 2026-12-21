// V1 pre-token events are human only. M2M access uses separate app clients.
exports.handler = async (event) => {
  const allowed = new Set(process.env.ALLOWED.split(',').map(value => value.toLowerCase()));
  const attrs = event.request.userAttributes;
  const reject = () => { throw new Error('Access denied'); };
  const google = /^google_([0-9]+)$/i.exec(event.userName);
  if (!google || allowed.size !== 2 || !allowed.has(attrs.email?.toLowerCase()) ||
      String(attrs.email_verified) !== 'true') reject();
  if (event.triggerSource === 'PreSignUp_ExternalProvider') {
    event.response.autoConfirmUser = true;
    return event;
  }
  if (!['TokenGeneration_HostedAuth', 'TokenGeneration_RefreshTokens'].includes(event.triggerSource)) reject();
  const identities = JSON.parse(attrs.identities || '[]');
  if (identities.length !== 1 || identities[0].providerName !== 'Google' ||
      identities[0].userId !== google[1]) reject();
  return event;
};

# Common Ground Android push boundary

Existing Google project: `co-parenting-517401` / `185081039449`.
Android package: `app.tesserix.coparenting`.
Expo owner/project: `@tesserix-org/co-parenting`,
`0f493aa9-2728-42a7-b17f-00a34e224765`.

Firebase Cloud Messaging is free. Firebase was added to the existing Google
project for this app; no Analytics, database, storage resource, subscription or
billing upgrade is requested. The Firebase Android client configuration belongs
in the application repository. Its API key is public client configuration,
restricted to the expected Android package/certificate and Firebase client APIs;
it does not authorize sending messages or reading family data.

Desired sender identity: `common-ground-expo-push@co-parenting-517401.iam.gserviceaccount.com`.
The project custom role `commonGroundPushSender` is defined in `sender-role.yaml`.
It permits only sending FCM messages and reading this project's metadata. It has
no user-data read, IAM/key administration, topic management or other-project role.
The JSON credential is retained only by EAS's managed FCM V1 credential boundary
for this application; it must never be written to source, Terraform state, logs,
mobile bundles or local plaintext files. Preserve the separate existing Play
submission credential and Android signing key. Do not rotate existing keys.

This Google setup is outside the AWS Terraform state, like the existing manual
Google OAuth client. Record activation/readback evidence in the application repo.
Any future owner-approved rotation must upload the new key and verify delivery
before explicitly approved revocation of the old key. An APK build and credential
assignment are not physical-device push acceptance.

`client-key-restrictions.json` records only public resource identifiers and desired
restrictions, never API key strings. The existing release certificate is SHA-1
`3adaf9964e8cb06538131aece270d11942650e5e`. The Firebase auto-created unused
browser key is restricted to the development site and Firebase Installations.
Live readback checked both keys and the public Android client's key mapping.

The EAS FCM V1 adapter requires a Google service-account JSON credential rather
than workload identity federation. This is a vendor constraint, isolated to the
narrow dedicated sender role; rotation/revocation still needs named approval.
The initial key was transferred directly in memory to EAS, never a local file.

Play Console read-only review on 14 December 2026 confirmed that Play-served
builds use separate existing app-signing certificates. The Android key policy
therefore includes all three existing Play certificate fingerprints, alongside
the direct-APK upload/signing certificate. All four entries use only the exact
Co-Parenting package. No Play signing key was changed, reset or rotated. The
updated API-key restriction was read back from Google before publication.

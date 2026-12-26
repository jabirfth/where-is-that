# Google Cloud setup for Drive sync (increment 3)

Done by the owner on 2026-12-24, before the increment 3 spec.

## Project

- Google Drive API enabled.
- OAuth consent screen: External, Testing mode, owner's account as test user, scope `drive.appdata` only (non-sensitive, no verification review).

## OAuth clients

Client IDs are not secret. No client secret is used or stored.

| Client | Type | Package / SHA-1 | Client ID |
|---|---|---|---|
| release | Android | `com.ilfaitout.whereisthat`, `9F:A4:E1:75:F4:BA:FA:46:90:A2:D1:EE:CC:35:D4:F1:84:C9:18:9F` (`C:\dev\keys\whereisthat-release.jks`, alias `whereisthat`) | `690770027554-1o188ffurimnd9vvdjqadi12rfvnvtgu.apps.googleusercontent.com` |
| debug | Android | `com.ilfaitout.whereisthat`, `8E:F6:F3:BD:A6:43:49:79:19:AA:FB:A3:37:0A:9A:1B:9A:31:C7:F2` (debug key on the owner's PC) | `690770027554-tha50ma9d9olr4d3sdggr8b93h55hitn.apps.googleusercontent.com` |
| web | Web application | no origins, no redirect URIs | `690770027554-8tt58l98ktvlngqej2uu7n0iu4721kc6.apps.googleusercontent.com` |

## How the app uses them

- Only the **web** client ID goes into the code, as `serverClientId` for `google_sign_in` 7.x. Without `google-services.json` it is mandatory on Android; a missing or wrong value gives `clientConfigurationError`, or `canceled` right after the account is chosen.
- The Android clients are never referenced in code: Google matches them by package name and the SHA-1 of the signing key.
- A build signed with any other key (another PC's debug key, the Play App Signing key) cannot sign in until an Android client with its SHA-1 is added.

## Still to do

- Increment 6: if the app goes through Google Play with Play App Signing, add an Android client with the SHA-1 shown in the Play Console.
- Before leaving Testing mode: publishing the consent screen. In Testing mode only listed test users can sign in, and their authorization expires after 7 days.

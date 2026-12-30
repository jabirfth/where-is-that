# Google Play internal testing: owner steps

How the owner publishes Where Is That to a few testers on Google Play internal testing. Written on 2026-12-30 for version 0.7.0 (version code 7), from [research.md, "Google Play internal testing"](../../specs/007-export-import-release/research.md#google-play-internal-testing). What to type in each form is in [play-listing.md](play-listing.md).

Only the owner can do these steps: they need the owner's Google account, payment and the permanent signing key. Nothing here goes in the repository: no key, password or address.

## 1. Developer account

1. Go to [Play Console](https://play.google.com/console/signup) and create a **personal** developer account (25 USD, paid once).
2. Verify your identity as asked.
3. New personal accounts must also verify a real Android device: install the Play Console app on your phone and follow its prompt ([help 14316361](https://support.google.com/googleplay/android-developer/answer/14316361)).

## 2. Create the app

1. In Play Console, **Create app**.
2. App name: *Where Is That*. Default language: English (United States). App, not game. Free.
3. Accept the declarations.

The package name `com.ilfaitout.whereisthat` is set by the first upload and cannot change afterwards.

## 3. Signing: use the permanent key, before the first upload

The app must be signed with the project's permanent key, so that APKs from CI and builds from Play update each other and testers keep their data. Play's 2026 default is a key Google makes; it must be changed **before the first App Bundle is uploaded** (and before any open test or production), as it cannot be changed later ([help 9842756](https://support.google.com/googleplay/android-developer/answer/9842756)).

1. **Test and release** › **Setup** › **App signing** (or, on the first release page, **Change app signing key**).
2. Choose **Export and upload a key from Java keystore**.
3. Download `pepk.jar` and the encryption public key that the page offers.
4. On the computer that holds the keystore, with JDK 17:

   ```bash
   java -jar pepk.jar --keystore=<path to the permanent keystore> --alias=<key alias> \
     --output=pepk-output.zip --include-cert --rsa-aes-encryption \
     --encryption-key-path=<downloaded encryption public key>
   ```

   It asks for the keystore and key passwords. Keep `pepk-output.zip` outside the repository, and delete it once uploaded.
5. Upload `pepk-output.zip` and save.

The same key is then the upload key: the bundles that CI signs are accepted as they are.

## 4. Privacy policy URL

Play needs a public page that cannot be edited by others, not a PDF ([help 10144311](https://support.google.com/googleplay/android-developer/answer/10144311)). The statement is [PRIVACY.md](../../PRIVACY.md) at the repository root.

**Privacy policy URL**: to be chosen by the owner (task T030).

- With GitHub Pages turned on (repository settings, *Pages*, branch `main`, folder `/`): `https://jabirfth.github.io/where-is-that/PRIVACY`.
- Without Pages: `https://github.com/jabirfth/where-is-that/blob/main/PRIVACY.md`. No Google source confirms that a github.com file page is accepted; if Play refuses it, turn Pages on.

Enter it in **Policy and programs** › **App content** › **Privacy policy**.

## 5. App content and store listing

In **App content**, answer each declaration as in [play-listing.md](play-listing.md): privacy policy, ads, app access, content rating, target audience, Data safety (internal testing is exempt, the answers are ready), government apps, financial features, health.

In **Store presence** › **Main store listing**, enter the name, the short and full descriptions, the icon, the feature graphic and the screenshots from [play-listing.md](play-listing.md).

## 6. Testers

1. **Test and release** › **Testing** › **Internal testing** › **Testers**.
2. **Create email list**, for example *Where Is That testers*, and add each tester's Google account address (up to 100).
3. Add a feedback URL or email if you want one, for example the GitHub issues page.

## 7. Upload the App Bundle

1. On GitHub, open the **Checks** run of the commit to publish on `main`, and download the `where-is-that-aab` artifact. It holds `app-release.aab`, signed with the permanent key (pull requests from forks get the debug key: never upload those).
2. Check the build in its log, step **Show the version and target SDK**: `versionCode='7'`, `versionName='0.7.0'`, `targetSdkVersion:'36'`.
3. **Internal testing** › **Create new release**, upload `app-release.aab`.
4. Release name: `0.7.0 (7)`. Release notes, for example: *First test version: record, place and find items; cloud backup and encryption; export and import.*
5. **Next**, review the warnings, then **Save and publish**.

Internal releases reach testers within minutes and may skip review ([help 9845334](https://support.google.com/googleplay/android-developer/answer/9845334)).

## 8. Invite the testers

1. **Internal testing** › **Testers** › **Copy link**.
2. Send the link to the testers. Each one opens it on their Android phone while signed in with the address on the list, accepts the invitation, then installs from the Play Store page the link opens.

A tester who installed an APK from CI before must uninstall it only if Play refuses the update; with the permanent key it updates in place and keeps the data.

## 9. Each later version

1. Raise the version in `app/pubspec.yaml`: the number after `+` (the version code) must grow with each upload, for example `0.8.0+8`.
2. Merge to `main`, download the new `where-is-that-aab` artifact, and create a new internal testing release with it.
3. Testers receive it as an update, with their items, places, photos and settings kept.

## Later: production

A new personal account needs a closed test with at least 12 testers for 14 days before it can apply for production ([help 14151465](https://support.google.com/googleplay/android-developer/answer/14151465)). That is outside this increment.

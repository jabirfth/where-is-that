# Where Is That

A minimalist mobile app to photograph your belongings, record where they are stored, and find them again. There is no server: your data stays on your phone and, if you choose, in your own cloud storage.

**Status**: testing (version 0.7.0). You can record an item with a photo, give it a name and a place, and find it by searching. Places can sit inside other places (Garage › Shelf 2 › Box 3), and each item shows its full path. You can rename, move and remove places, see what a place holds, and move or delete several items at once, with undo. Everything works offline, and everything can be exported to one file and imported on another phone. The whole app works with TalkBack and the largest text sizes.

## Cloud backup (Android)

After your first item, the app offers to keep a copy in your Google Drive. Nothing leaves the phone until you accept, and you can also connect later from Settings (the gear next to Places).

- **What is copied**: items, their names and places, places and deletions, compressed on the phone before upload. The copy sits in a hidden folder of your Drive that only this app can see; the app cannot see your other files.
- **What it gives you**: reinstall the app, or install it on a second phone, sign in with the same Google account, and your items come back. Two phones stay in step, even after changes made offline on both.
- **Settings** shows the account, the time of the last backup and any problem, and has *Back up now* and *Disconnect*. Disconnecting keeps the copy in your Drive. To delete it, remove Where Is That from the apps connected to your Google Drive (Drive settings, *Manage apps*).

## Photo backup (Android)

Photos are not copied unless you switch on *Back up photos* in Settings, after connecting Google Drive. Until then, another phone shows a placeholder instead of the photo.

- **What is sent**: a compressed copy of each photo (at most 1600 pixels on its longest side, without the location and camera details a photo file can hold), to the same hidden folder. The photos on your phone, and in your gallery, stay as they were taken.
- **Space**: before you switch it on, the app says about how much of your Drive the photos on this phone will take. Settings then shows the photos left to send or to download, and the space they use.
- **Wi-Fi only** (on by default): photos move only on Wi-Fi, not on mobile data or a phone hotspot. Your items and places still sync on any connection.
- **Every phone**: the choice applies to every phone signed in to the same Google account. Each one downloads the photos it is missing, so a reinstalled app gets them back too.
- **Switching it off**: phones stop sending and downloading photos. The photos already in your Drive are kept. When you delete an item, its photo is removed from your Drive about a day later, while photo backup is on.
- **Reinstalling with photo backup off**: if your Drive still holds photos of your items, the app asks once whether to download them. Photo backup stays off and nothing is sent.

## Encryption (Android)

You can encrypt the copy in your Google Drive: switch on *Encrypt the cloud copy* in Settings, after connecting Google Drive. It is off by default.

- **What it protects**: your items, names, notes, places and photos in Drive, so that someone with access to your Google account, or Google itself, cannot read them. Everything is compressed on the phone, then encrypted (AES-256-GCM), before it is sent. The data on your phone is not changed.
- **Passphrase and recovery code**: you choose a passphrase of at least 12 characters, then the app shows a recovery code once. Keep the code somewhere safe, such as a password manager; *Share* sends it to another app. Either one opens your backup on a new phone or after a reinstall. The phones you already use keep the key in Android's secure storage and do not ask again.
- **Losing both**: without the passphrase and the recovery code, the encrypted cloud copy cannot be opened by anyone, the app included. The items and photos on your phones are not affected. On a new phone, *I have neither* deletes the old cloud copy for good and starts a new one from that phone.
- **Other phones**: a phone that does not hold the key stops sending and asks for the passphrase or the code. Everything still works on it offline in the meantime.
- **Changing them**: Settings has *Change passphrase* and *New recovery code*. A change replaces what is stored in your backup; someone who already copied your backup and knows the old one could still open that copy. To shut them out, switch encryption off and on again: that makes a new key.
- **Switching it off**: asks for the passphrase or the code, then rewrites every file without encryption, on every phone, as before. Photos are rewritten on Wi-Fi only, whichever way you switch.

The app never uses Android's own backup. On iOS, cloud backup comes in a later version.

## Export and import

*Export* in Settings saves everything to one file (`where-is-that-YYYY-MM-DD.wit`) that you can keep somewhere safe or move to another phone. It needs no connection and no account.

- **What the file holds**: your items, their names and places, your places, deletions, and the photos on this phone. Cloud connection details, encryption keys and settings are not in it. Photos that are not on this phone (still in Drive only) are left out, and the app says how many.
- **Photos**: *Compressed, as in the cloud* (1600 pixels, a much smaller file) or *As kept on this phone* (full quality). The screen shows about how big the file will be, and checks that the phone has the space.
- **Protection**: off by default, and the app says so before you share the file. Switch on *Protect with a passphrase* to encrypt it (AES-256-GCM, key from Argon2id) with a passphrase of at least 12 characters, for this file only. Without it, nobody can open the file, the app included.
- **Sharing**: when the file is ready, *Share* sends it to another app and *Save to phone* puts it in a folder you choose. You can keep using the app while the file is made.
- **Import**: *Import* in Settings opens a file and shows what it holds before anything changes. The whole file is checked first: a damaged, cut or foreign file, or a wrong passphrase, changes nothing.
- **Merging**: on a phone that already has data, the import works like a sync between two phones. For an item or place on both, the most recent change is kept; nothing on the phone is deleted unless the file deletes it; importing the same file twice adds nothing. With cloud backup on, the result is sent at the next sync.

## Supported phones

- Android 7.0 or later
- iOS 15 or later (compiled on every change, not released yet)

## Build and run

You need [Flutter](https://docs.flutter.dev/install) 3.50.3, JDK 17 and Android SDK 36.

```bash
cd app
flutter pub get
dart run build_runner build   # generates the database code
flutter run                   # on a connected phone or emulator
flutter build apk --release   # creates build/app/outputs/flutter-apk/app-release.apk
```

### Release signing

Release builds are signed with the project's permanent key when `app/android/key.properties` exists, and with your computer's debug key otherwise. The file is never committed; it holds:

```properties
storeFile=C:/path/to/whereisthat-release.jks
storePassword=...
keyAlias=whereisthat
keyPassword=...
```

GitHub builds read the same values from the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`.

Android installs a new version over the old one, keeping the data, only when both are signed with the same key. Changing between keys means uninstalling first, which deletes the app's data.

## Before your first commit

Install [Gitleaks](https://github.com/gitleaks/gitleaks), then enable the check that refuses commits containing passwords, keys or private addresses:

```bash
git config core.hooksPath .githooks
```

The check also requires a GitHub noreply address as commit author. To block other private words, list them one per line in `.git/info/private-words`, which stays on your computer.

## Change the database

After changing a table in `app/lib/data/database.dart`, raise `schemaVersion`, then run:

```bash
cd app
dart run build_runner build
dart run drift_dev make-migrations   # saves the new schema and the migration test helpers
```

Write the migration step and its test in `app/test/drift/app_database/migration_test.dart` before the migration code, and commit the files it generates.

## Check a change

```bash
cd app
dart format lib test tool
dart run build_runner build
flutter analyze
flutter test
dart run tool/check_licenses.dart
```

GitHub runs the same checks on every pull request, plus the Android and iOS builds. To download the Android files, open the run in the Actions tab and choose `where-is-that-apk` (to install directly) or `where-is-that-aab` (the App Bundle for Google Play, see [the owner steps](docs/release/internal-testing.md)).

## Project documents

- [Rules that every change follows](.specify/memory/constitution.md)
- [Documentation index](docs/README.md)
- [Privacy statement](PRIVACY.md)
- [Specifications](specs/)

## Licence

[Apache-2.0](LICENSE)

# Where Is That

A minimalist mobile app to photograph your belongings, record where they are stored, and find them again. There is no server: your data stays on your phone and, if you choose, in your own cloud storage.

**Status**: early development (version 0.4.0). You can record an item with a photo, give it a name and a place, and find it by searching. Places can sit inside other places (Garage › Shelf 2 › Box 3), and each item shows its full path. You can rename, move and remove places, see what a place holds, and move or delete several items at once, with undo. Everything works offline.

## Cloud backup (Android)

After your first item, the app offers to keep a copy in your Google Drive. Nothing leaves the phone until you accept, and you can also connect later from Settings (the gear next to Places).

- **What is copied**: items, their names and places, places and deletions, compressed on the phone before upload. The copy sits in a hidden folder of your Drive that only this app can see; the app cannot see your other files.
- **What it gives you**: reinstall the app, or install it on a second phone, sign in with the same Google account, and your items come back. Two phones stay in step, even after changes made offline on both.
- **Not copied yet**: photos. On another phone, an item shows a placeholder instead of its photo. Settings says so.
- **Settings** shows the account, the time of the last backup and any problem, and has *Back up now* and *Disconnect*. Disconnecting keeps the copy in your Drive. To delete it, remove Where Is That from the apps connected to your Google Drive (Drive settings, *Manage apps*).

The app never uses Android's own backup. On iOS, cloud backup comes in a later version.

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

GitHub runs the same checks on every pull request, plus the Android and iOS builds. To download the Android file, open the run in the Actions tab and choose `where-is-that-apk`.

## Project documents

- [Rules that every change follows](.specify/memory/constitution.md)
- [Documentation index](docs/README.md)
- [Specifications](specs/)

## Licence

[Apache-2.0](LICENSE)

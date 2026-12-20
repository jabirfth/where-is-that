# Where Is That

A minimalist mobile app to photograph your belongings, record where they are stored, and find them again. There is no server: your data stays on your phone and, if you choose, in your own cloud storage.

**Status**: early development. The app opens on an empty home screen; recording items comes next.

## Supported phones

- Android 7.0 or later
- iOS 15 or later (compiled on every change, not released yet)

## Build and run

You need [Flutter](https://docs.flutter.dev/install) 3.50.3, JDK 17 and Android SDK 36.

```bash
cd app
flutter pub get
flutter run                  # on a connected phone or emulator
flutter build apk --release  # creates build/app/outputs/flutter-apk/app-release.apk
```

Uninstall any version built on another computer before installing yours: Android refuses to replace an app signed with a different key. Uninstalling deletes the app's data.

## Before your first commit

Install [Gitleaks](https://github.com/gitleaks/gitleaks), then enable the check that refuses commits containing passwords, keys or private addresses:

```bash
git config core.hooksPath .githooks
```

The check also requires a GitHub noreply address as commit author. To block other private words, list them one per line in `.git/info/private-words`, which stays on your computer.

## Check a change

```bash
cd app
dart format lib test tool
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

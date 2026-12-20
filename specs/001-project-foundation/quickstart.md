# Quickstart and validation: Project Foundation

## Prerequisites

Flutter 3.50.3, JDK 17, Android SDK 36. On the owner's PC, see the [toolchain notes](../../docs/analysis/2026-12-20-windows-android-toolchain.md).

## Automatic validation, from `app/`

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
flutter test
dart run tool/check_licenses.dart
flutter build apk --release
```

Expected: every command succeeds. The APK is in `build/app/outputs/flutter-apk/app-release.apk`.

## Manual validation on a phone

| # | Check | Covers |
|---|---|---|
| 1 | Install the APK in airplane mode and open it: name and empty message, no other step | US1-1, US1-2, SC-001 |
| 2 | The home screen appears within 3 seconds | SC-002 |
| 3 | Switch the phone to dark theme: dark screen, readable text | US1-3 |
| 4 | Set the largest text size: all text is visible | Edge case |
| 5 | App details in Android settings list no permission | FR-003 |

## Deliberate faults on GitHub, each in its own pull request

| # | Fault | Expected |
|---|---|---|
| 1 | Change an expected text in a test | "Tests" fails |
| 2 | Add a syntax error to `ios/Runner/AppDelegate.swift` | "iOS build" fails, "Android build" passes |
| 3 | Add a GPL-licensed package | "Licences" fails and names it |

Close these pull requests without merging.

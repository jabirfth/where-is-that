# Implementation Plan: Project Foundation

**Branch**: `001-project-foundation` | **Date**: 2026-12-20 | **Spec**: [spec.md](./spec.md)

## Summary

A Flutter app with one home screen (app name and empty message), localised text and light/dark themes. A GitHub Actions workflow runs five independent checks on every pull request: code quality, tests, licences, Android build, iOS build. The licence check is a small Dart tool in the repository, written test-first.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3 (stable)

**Primary Dependencies**: Flutter SDK, `material_ui` 1.14 (BSD-3), `flutter_localizations`, `intl`. Other libraries from the delivery plan are added by the increment that first needs them.

**Storage**: none in this increment

**Testing**: `flutter_test`; manual checks on a phone, listed in [quickstart.md](./quickstart.md)

**Target Platform**: Android 7.0 (API 24) and later; iOS 15 and later, build only

**Project Type**: mobile app

**Performance Goals**: home screen visible within 3 seconds (SC-002)

**Constraints**: works offline; no permission requested; no GPL or AGPL dependency

**Scale/Scope**: one screen

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass: no network use |
| II. No server | Pass: no server, no analytics |
| III. Consent | Pass: nothing leaves the phone, no permission requested |
| IV. Minimal interaction | Pass: no step at first launch. Tap budgets start with increment 1 |
| V. Compact by default | Not applicable: nothing is uploaded |
| VI. Test-first | Pass: no data code yet; the licence tool and the screen are still tested first |
| VII. Free and open source | Pass: enforced by the licence check |

Re-checked after design: no violation, so no complexity to justify.

## Project Structure

### Documentation (this feature)

```text
specs/001-project-foundation/
├── spec.md
├── plan.md
├── research.md
├── quickstart.md
├── tasks.md
└── checklists/requirements.md
```

There is no `data-model.md` (no data yet) and no `contracts/` (no external interface).

### Source Code (repository root)

```text
app/
├── lib/
│   ├── main.dart                 # starts the app
│   ├── app.dart                  # themes and translations
│   ├── features/home/home_screen.dart
│   └── l10n/app_en.arb           # English text
├── test/
│   ├── features/home/home_screen_test.dart
│   └── tool/license_policy_test.dart
├── tool/
│   ├── license_policy.dart       # recognises and judges a licence text
│   └── check_licenses.dart       # runs the policy on every resolved package
├── android/
└── ios/
.github/workflows/ci.yml
.gitattributes
LICENSE
README.md
```

**Structure Decision**: one Flutter project in `app/`. The `data/`, `sync/` and `crypto/` folders are created when an increment needs them.

## Automatic checks

| Check | Runner | Command (from `app/`) |
|---|---|---|
| Code quality | Linux | `dart format --set-exit-if-changed`, `flutter analyze` |
| Tests | Linux | `flutter test` |
| Licences | Linux | `dart run tool/check_licenses.dart` |
| Android build | Linux | `flutter build apk --release`, APK kept as a download |
| iOS build | macOS | `flutter build ios --release --no-codesign` |

Each check is a separate job, so a failure names itself (FR-007).

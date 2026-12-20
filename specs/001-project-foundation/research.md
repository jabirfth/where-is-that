# Research: Project Foundation

## CI actions

- **Decision**: `actions/checkout` 7.0.1, `actions/setup-java` 6.3.0, `subosito/flutter-action` 2.24.0, `actions/upload-artifact` 7.0.2, each pinned to its commit hash. All are MIT. The workflow has read-only access to the repository.
- **Rationale**: a tag can be moved to different code; a hash cannot.
- **Alternatives**: tags only (less safe); a Docker image for the Linux jobs (more to maintain, no need yet).

## Flutter version

- **Decision**: exactly 3.50.3 in CI, the same as on the development PC.
- **Rationale**: a Flutter release cannot then break the checks unexpectedly. Upgrades are deliberate changes.

## Licence check

- **Decision**: a small Dart tool that reads the resolved package list, recognises each package's licence text, and fails on anything outside MIT, BSD, Apache-2.0, ISC, Zlib or an explicit reviewed exception. Packages shipped inside the Flutter SDK are covered by the Flutter SDK itself.
- **Rationale**: no extra dependency, and an unknown licence fails instead of passing silently.
- **Limit**: it covers Dart and Flutter packages. Native Android and iOS libraries pulled in by plugins are reviewed by hand when a plugin is added; there are none in this increment.

## Network failures in CI

- **Seen**: on 2026-12-20 one Android build failed because Gradle could not download a plugin. A re-run of that job passed.
- **Action**: re-run the failed job once before investigating. If it happens again, cache Gradle downloads in the Android job.

## Android signing

- **Decision**: the installable file is a release build signed with the debug key of the machine that built it.
- **Consequence**: a phone refuses to update an app built on one machine with a file built on another. The app must be uninstalled first, **which deletes its data**.
- **Follow-up**: create a permanent signing key before anyone stores real data, so during increment 1.

## Supported versions

- **Decision**: Flutter's defaults, Android 7.0 (API 24) and iOS 15.
- **Rationale**: no library in the plan is known to need more; each plugin is checked when added.

## Material Design package

- **Decision**: use `material_ui`, which the Flutter 3.50 project template now adds in place of the Material library inside the SDK. Its own translation delegates are used.
- **Watch**: plugins that still use the old library need the package's compatibility bridge. Check this when adding one with its own screens.

## State management and navigation

- **Decision**: `flutter_riverpod` and `go_router` are not added yet.
- **Rationale**: one static screen has no state and no navigation.

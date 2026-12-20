# Tasks: Project Foundation

**Input**: Design documents from `/specs/001-project-foundation/`

**Format**: `[ID] [P?] [Story] Description`. `[P]` means it can run in parallel with its neighbours.

## Phase 1: Setup

- [X] T001 Create the Flutter project in `app/` for Android and iOS with identifier `com.ilfaitout.whereisthat`
- [X] T002 [P] Add `LICENSE` (Apache-2.0), `.gitattributes` and `.gitignore` at the repository root
- [X] T003 [P] Configure translations in `app/l10n.yaml`, `app/lib/l10n/app_en.arb` and `app/pubspec.yaml`

## Phase 2: User Story 1 - Install and open the app (P1)

**Independent test**: install the APK on a phone in airplane mode and open it.

- [X] T004 [US1] Write failing tests in `app/test/features/home/home_screen_test.dart`: name and message, dark theme, largest text size on a small screen
- [X] T005 [US1] Implement `app/lib/main.dart`, `app/lib/app.dart` and `app/lib/features/home/home_screen.dart` until T004 passes
- [X] T006 [US1] Set the displayed name in `app/android/app/src/main/AndroidManifest.xml` and `app/ios/Runner/Info.plist`
- [X] T007 [US1] Build the release APK and verify its identifier, name, minimum version and permissions

## Phase 3: User Story 3 - Only allowed licences (P3)

Done before User Story 2 because the automatic checks call this tool.

- [X] T008 [US3] Write failing tests in `app/test/tool/license_policy_test.dart`: allowed, GPL, AGPL, unknown and missing licences
- [X] T009 [US3] Implement `app/tool/license_policy.dart` until T008 passes
- [X] T010 [US3] Implement `app/tool/check_licenses.dart` and run it on the real project

## Phase 4: User Story 2 - Automatic checks (P2)

- [X] T011 [US2] Create `.github/workflows/ci.yml` with the five jobs from plan.md
- [X] T012 [US2] Run the same commands locally (on Windows; Linux and macOS are confirmed by T015)

## Phase 5: Finish

- [X] T013 [P] Write `README.md`: purpose, minimum versions, build and run instructions
- [X] T014 Run every automatic step of `quickstart.md`
- [X] T015 Commit and push to GitHub, then confirm all five checks pass
- [X] T016 Push the three deliberate faults and confirm each is detected (pull requests 2 to 4, closed)
- [X] T017 **Owner**: manual validation on a phone (all five checks passed, 2026-12-20)

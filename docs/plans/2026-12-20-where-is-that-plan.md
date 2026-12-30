# Where Is That: technology choice and delivery plan

## Context

A new minimalist mobile app to photograph belongings, record where they are stored (house > room > box), and find them again. There is no server: data lives on the phone and in the user's own cloud, Google Drive on Android and iCloud on iOS. The workspace was empty when this plan was written.

**Your decisions**
- Purpose: find my belongings.
- Sync stays within one platform. Changing platform uses an export/import file.
- Flutter.
- No Mac and no Apple account yet, so **Android ships first** and iCloud comes last.

**Project identity** (provided 2026-12-20)
- App identifier, Android and iOS: `com.ilfaitout.whereisthat`. It cannot change after publication.
- Repository: https://github.com/jabirfth/where-is-that (public).
- Commit author: `jabirfth <jabirfth@users.noreply.github.com>`, set in this repository only.

**Working assumptions (correct any that are wrong)**
- "Stored in cloud" means local-first: the app works offline from a local database, and the cloud holds the durable copy.
- Photo sync is **off** by default. Photos then exist only on that phone, and other devices show a placeholder. Settings says so plainly.
- **Compression applies to all application data sent to the cloud** (items, locations, settings, and photos when photo sync is on). It happens on the device during sync, before upload, and is always on.
- On the phone, the app keeps its photos at captured quality. The cloud, and any other device that downloads from it, gets the compressed version. Gallery originals are never touched.
- One user, no sharing between accounts. English first, with text ready for translation.

## Technologies

Versions, dates and licences were checked on pub.dev and GitHub on 2026-12-20, except rows marked *.

| Need | Choice | Licence |
|---|---|---|
| App and UI | Flutter / Dart, Material 3 through `material_ui` 1.14 | BSD-3 |
| State, navigation | `flutter_riverpod` 3.5, `go_router` 18.2 | MIT, BSD-3 |
| Local database, search | `drift` 2.36 on SQLite, FTS5 full-text search | MIT (SQLite: public domain *) |
| Photo capture/import | `image_picker` 1.2 | Apache-2.0 / BSD-3 |
| Photo compression | `flutter_image_compress` 2.5 (WebP) | MIT |
| Data compression | gzip from `dart:io` * | BSD-3 |
| Google Drive | `google_sign_in` 7.2, `extension_google_sign_in_as_googleapis_auth` 3.0, `googleapis` 19.0 | BSD-3 |
| iCloud | `icloud_storage_plus` 4.5 (released Nov 2026; the original `icloud_storage` dates from Jan 2023) | MIT |
| Encryption | `cryptography` 2.9 (AES-256-GCM), `hashlib` 4.2 (Argon2id, HKDF), `flutter_secure_storage` 11.2 | Apache-2.0, BSD-3, BSD-3 |
| Background sync | `workmanager` 0.10, `connectivity_plus` 7.3 | MIT, BSD-3 |
| Export/import | `share_plus` 13.3, `file_picker` 13.6.3 (save and pick the file); an own streamed format with gzip from `dart:io`, so no `archive` | BSD-3, MIT |
| Tests | `flutter_test`, `integration_test` *, `mocktail` 1.0 | BSD-3, BSD-3, MIT |
| Spec workflow | GitHub Spec Kit 1.5 | MIT |
| CI | GitHub Actions (free for public repositories *) | hosted service |
| Local containers (optional) | Docker for Windows, already installed by the user | free for personal use * |

**Limits of "free and open"**
- Every library is open source, but Google Play services, the Drive API, iCloud and Xcode are proprietary. They are unavoidable with this storage choice.
- Store fees: Google Play 25 USD once, Apple 99 USD/year. Development and Android testing cost nothing.
- Project licence: Apache-2.0. Avoid GPL dependencies, which conflict with App Store terms.

## Architecture

```
UI (Flutter) -> Repositories -> Drift/SQLite + photo files   (always local, instant)
                                      |
                                 Sync engine -> Codec: compress -> [AES-GCM if enabled]
                                      |         (data: JSON + gzip, photos: WebP)
                                      |
                              CloudStore interface
                     DriveStore (Android) | ICloudStore (iOS) | FakeStore (tests)
```

- **`CloudStore`** has only `list`, `read`, `write`, `delete`. Nothing else knows which platform is running.
- **Drive** uses the hidden `appDataFolder` with the `drive.appdata` scope. Google classes it as non-sensitive, so only basic verification applies, and the app cannot see the user's other files. Disconnecting the app from Drive deletes this folder; Settings must warn about it.
- **Compression**: every upload goes through the codec, so no code path can send uncompressed data. Downloads are decompressed on the device. Photos are not gzipped as well, because WebP is already compressed.
- **Data model**: `Location` (id, parentId, name), `Item` (id, name, note, locationId), `Photo` (id, itemId), `Setting` (key, value) for preferences shared between devices. All have a change timestamp and a deleted marker. Device-only choices, such as "photos on Wi-Fi only", stay local; photo sync on or off is shared by every phone of the account (increment 4 clarification).
- **Sync**: each device writes only its own compressed state file and merges the others' files; the latest change to a record wins. Devices never overwrite each other's file, so neither cloud needs locking. Uploads are grouped and skipped when nothing changed.
- **Photos**: compressed at upload to WebP, longest side 2048 px, quality about 80. Files are named by photo id, uploaded once, Wi-Fi only by default. The phone also keeps a small local thumbnail for fast lists.
- **Encryption (opt-in)**: a random data key is protected by a passphrase (Argon2id) and by a recovery code. Compression runs before encryption. Switching it on or off rewrites the cloud files. **Losing both passphrase and recovery code makes the cloud copy unrecoverable**; the screen must say this before activation.

## User experience: tap budget

| Task | Maximum | How |
|---|---|---|
| Add an item | 3 taps | Add, shutter, confirm. Saved at once in the last-used location; name and location are editable inline |
| Find an item | 1 tap + typing | App opens on search and recent items; results show photo and full location path |
| Move an item | 3 taps | Open item, tap location, pick recent location |
| First launch | 0 mandatory steps | No account screen. Cloud connection is offered after the first item |

Three screens only: Home/search, Item, Settings. One accent colour, system light/dark theme, undo instead of confirmation dialogs.

## Spec Driven Development flow

`/speckit-constitution` runs once. Every increment then repeats the same loop on its own branch:

1. `/speckit-specify`: what and why, user stories, measurable acceptance criteria, no technology.
2. **Your review of the spec.** No code before approval.
3. `/speckit-plan`: technical design, using the stack above.
4. `/speckit-tasks`: small ordered tasks, with tests first.
5. `/speckit-implement`: code until acceptance tests pass.
6. **Demo on a phone**, then merge, tag a release, and feed what was learned into the next spec.

**Constitution principles**: local-first; no server; tap budgets are acceptance criteria; free open-source dependencies only; nothing leaves the phone without consent; merge, codec and crypto are written test-first; both platforms must compile on every merge.

## Increments

Each one ends with an installable Android app. Specs are written one at a time, not all upfront.

| # | Increment | Done when |
|---|---|---|
| 0 | Foundation: toolchain, git, Spec Kit, constitution, empty app, CI | CI produces an APK and an unsigned iOS build |
| 1 | Add and find items, offline: photo, name, flat location, search, delete with undo | Add in 3 taps, find in 1; data survives restart and updates |
| 2 | Organise: nested locations, rename and remove places, move several items | Location path shown everywhere; move in 3 taps |
| **MVP** | **Use it yourself for a few days and adjust the backlog** | |
| 3 | Cloud sync on Google Drive of all non-photo data, compressed | Every uploaded file is compressed; reinstalling restores all non-photo data; two phones converge after offline edits |
| 4 | Optional photo sync, compressed | Off: no photo is uploaded. On: compressed photos appear on a second phone; local photos are unchanged |
| 5 | Optional encryption | Cloud files unreadable without key; recovery code works on a new phone |
| 6 | Export/import file, accessibility, Android release | Export then import gives identical data; published for testing |
| 7 | iOS and iCloud *(needs Apple account and an iPhone)* | Scenarios of increments 1 to 6 pass on iPhone |

**iOS until increment 7**: CI compiles it on a macOS runner without signing, so incompatibilities show early. Real iCloud behaviour cannot be tested before you have the account, which makes this the main remaining risk.

## Docker: optional, for tests and local runs

- **Useful for**: running analysis, tests, the licence check and the Android build in a clean Linux environment, close to the Linux part of CI.
- **Not used for**: iOS builds, which need macOS, or running the app, which uses a phone or emulator connected to Windows.
- Direct Flutter commands on Windows stay the default because they are faster. A container is added only when a result differs between the PC and CI, or when an increment needs it.

## Working rules (every session)

**Documents live in `docs/`**
- `docs/plans/`: plans, named `YYYY-MM-DD-topic.md`. `docs/analysis/`: research and analysis, same naming.
- `docs/README.md`: index with one line and a status (active, done, replaced) per document. Each session reads the index first and opens only the documents its task needs.
- Spec Kit files stay in `specs/` and `.specify/`, where its commands expect them; the index links to them.

**Lighter models and sub-agents**

| Work | Runs on |
|---|---|
| Mechanical tasks: renames, boilerplate, formatting, index updates, running checks | Haiku sub-agent |
| Code analysis, discovery, web research | Haiku sub-agent for lookups, Sonnet when judgement is needed; returns a short summary |
| Specs, architecture, sync and encryption code, final review | Main session model |

Sub-agents are used only when they save work: a one-line edit or single lookup is done directly. Findings worth keeping are saved in `docs/analysis/`.

## Step 0: move the plan and record the rules (done 2026-12-20)

1. Move this plan to `docs/plans/2026-12-20-where-is-that-plan.md`, leaving no second copy in `~/.claude/plans`.
2. Create `docs/README.md`.
3. Create `c:\dev\workspace\where-is-that\CLAUDE.md` with the working rules. It is loaded whether a session opens in the root or in `docs/`.
4. Set the `plansDirectory` project setting so plan mode writes to `docs/plans/` directly. Check that it works from `docs/`, where sessions currently start.

## Then: increment 0

1. Tools. **Done**: Flutter 3.50.3 in `C:\dev\worktools\flutter`, `uv`; existing JDK 17.0.3 in `C:\dev\worktools\java\jdk-17.0.3`. Android SDK 36 and NDK in `C:\dev\worktools\android`, with licences accepted by the user. A test app builds. Android Studio is not needed. Details: [toolchain analysis](../analysis/2026-12-20-windows-android-toolchain.md).
2. **Done**: `git init` in `c:\dev\workspace\where-is-that`, with the GitHub repository as `origin`. Nothing is committed or pushed yet.
3. **Done**: Spec Kit 1.5.1 installed and initialised with the Claude integration.
4. Constitution v1.0.0 **approved** 2026-12-20. Increment 0 spec **approved** 2026-12-20.
5. **Done** 2026-12-20: app, checks, phone test, deliberate faults; merged in pull request 1. ([tasks](../../specs/001-project-foundation/tasks.md)).
6. Increment 1 spec **approved** 2026-12-21. **Done** 2026-12-22: record, place, search and delete with undo; phone checks passed; permanent release key in CI secrets; merged in pull request 5.
7. Increment 2 spec **approved** 2026-12-22 (organise). **Done** 2026-12-23: nested places, Places screen, group move and delete; phone checks passed; merged in pull request 7. **Next: the MVP period** (use the app for a few days and adjust the backlog), then increment 3 spec (cloud sync).
8. Increment 3 spec **approved** 2026-12-24 (cloud sync). Implemented 2026-12-24: compressed sync of items and places to the hidden app folder of Google Drive, restore after reinstall, merge per detail for several phones, Settings screen. Phone checks passed 2026-12-25, after a fix: a revoked Google access now asks to sign in again instead of retrying forever.
9. Increment 4 spec **approved** 2026-12-26 (photo sync). Implemented 2026-12-26: one shared on/off setting for the account, compressed copies (1600 px, no EXIF) sent after each sync without holding it up, missing photos downloaded newest first and checked, Wi-Fi only by default, cloud photos no item needs removed after 24 hours. Amended 2026-12-27 after the phone checks: the on/off choice is sent at once, and a reinstall with photo backup off offers once to download the photos in Drive (FR-022). Phone checks passed 2026-12-27.
10. Increment 5 spec **approved** 2026-12-29 (optional encryption). Implemented 2026-12-29: one data key per account, sealed with AES-256-GCM after compression and protected by a passphrase (Argon2id) and a recovery code; the key stays in Android's secure storage; switching on, off, changing the passphrase or code, and starting over when both are lost; files are rewritten in place, photos on Wi-Fi only. `hashlib` 4.2 provides Argon2id and HKDF. Phone checks passed 2026-12-30; merged.
11. Increment 6 spec **approved** 2026-12-30 (export and import file, accessibility, Google Play internal testing). Implemented 2026-12-30: one export file in an own streamed format (gzip data, photos as kept or compressed, an end check), optionally protected by its own passphrase (Argon2id, AES-256-GCM); import checks the whole file before changing anything, then merges it like a sync; screen-reader and large-text checks on every screen; App Bundle in CI, privacy statement, Play listing and owner steps in `docs/release/`. `file_picker` 13.6.3 saves and picks the file. Waiting for the phone checks and the first internal testing upload.

Files and folders:
- `.specify/memory/constitution.md`, `specs/NNN-name/{spec,plan,tasks}.md`
- `app/lib/{data,sync,crypto,features}/`, `app/test/`, `app/integration_test/`
- `docs/architecture.md`, `.github/workflows/ci.yml`, `LICENSE`, `CLAUDE.md`

Pushing to the repository is allowed by the user. A pre-commit hook (`.githooks/pre-commit`, with Gitleaks) refuses sensitive data.

Increment 3 merged 2026-12-26 in pull request 8. The Google Cloud project for increment 3 was set up on 2026-12-24 ([setup](../analysis/2026-12-24-google-cloud-setup.md)).

## Verification

- **Every merge (CI)**: `flutter analyze`, `flutter test`, `flutter build apk`, `flutter build ios --no-codesign`, dependency licence check.
- **Sync engine**: randomised tests with `FakeStore`, where several simulated devices edit offline in any order and must reach the same state. Also interrupted uploads and corrupt files.
- **Codec and crypto**: round-trip tests, published test vectors, wrong passphrase and tampered file rejected.
- **Tap budgets**: integration tests count the taps inside the app. Camera steps are checked by hand.
- **Compression**: tests confirm that everything reaching `FakeStore` went through the codec, record compressed against raw size for 1,000 items, and check that no change means no upload.
- **Each demo**: on a real Android phone, including airplane mode, reinstall, and (from increment 3) a second device.

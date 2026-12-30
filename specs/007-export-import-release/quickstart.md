# Quickstart: Export and Import, Accessibility, Android Release

How to check the increment. Commands run from `app/`, with Flutter at `C:\dev\worktools\flutter\bin`.

## Automated

1. `flutter analyze`: no issues.
2. `flutter test`: the whole suite passes, including:
   - **Format**: round trip, plain and protected; every damage case of [data-model.md](./data-model.md), "Validation on import"; a wrong passphrase; a newer format; bytes after the End entry.
   - **Export then import** onto an empty phone: the records are equal field by field (1,000 items, 100 places, 200 photos; SC-001). A second import changes nothing (SC-002).
   - **Merge onto a phone with data**: the latest change wins, nothing the file does not delete is deleted, and an item under a removed place keeps a place.
   - **Faults** (SC-003): an import stopped after the photos and before the transaction; out of space; a cancelled export leaves no file.
   - **Sync**: an import during a sync waits, and the imported records are uploaded compressed, and sealed when encryption is on.
   - **Accessibility**: the export and import screens meet contrast, labels and tap sizes in both themes, and fit at the largest text size.
3. `dart run tool/check_licenses.dart`: every package allowed, `file_picker` included.
4. `bash tool/integration_tests.sh`: on the emulator or a phone. The export timing test prints the time for 200 photos, compressed and as kept.
5. `flutter build appbundle --release` and `flutter build apk --release`:
   - version code 7, version name 0.7.0;
   - target API 36;
   - no new Android permission compared with 0.6.0.

## Owner checks on phones

1. **Export offline** (US1): airplane mode, 50 items, 3 levels of places, 30 photos. Export with compressed photos: the counts and the size are shown first. **Save to phone**, then check the file in the Files app. Export again as kept and **Share** it to email or Drive.
2. **Import on a second phone** (US2): no data yet, any account or none. Import the file: the same items, places and photos, and search finds 10 known names. Import again: nothing doubles.
3. **Merge** (US2-3): on phone A, rename an item after the export. Import the older file on A: the new name stays.
4. **Protected file** (US3): export with a passphrase.
   - Open the file in a text viewer: no name can be read.
   - On the other phone, a wrong passphrase is refused and changes nothing; the right one imports.
5. **Bad files** (US6):
   - a picture;
   - the export cut short (copy part of it on a PC);
   - the export with the airplane mode toggled during the import, then the app closed.
   Each time the data is unchanged and the message says why.
6. **Timing** (SC-004): 1,000 items with 200 photos. Note the export time in both choices and the import time.
7. **TalkBack** (US4): with TalkBack on, add an item, find it and move it, counting actions against the tap budgets. Then export. Every control is named, and progress and errors are announced.
8. **Largest text and display size** (US4): open every screen. Nothing is cut off or overlaps, and every screen scrolls.
9. **Play internal testing** (US5): follow [docs/release/internal-testing.md](../../docs/release/internal-testing.md).
   - A tester who never had the app installs it from the invitation in under 5 minutes.
   - Then upload 0.7.1 or the next build: the tester updates and keeps their data (SC-009).

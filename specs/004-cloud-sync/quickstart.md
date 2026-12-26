# Quickstart: Cloud Sync checks

## Prerequisites

- The Google Cloud project and its three OAuth clients ([setup](../../docs/analysis/2026-12-24-google-cloud-setup.md)), with the owner's account listed as a test user.
- Two Android phones, or one phone and an emulator with Google Play, signed in to that account.
- A release build (signed with the release key) from CI or `flutter build apk --release`. A debug build from `flutter run` also works on this PC.

## Automated

From `app/`:

```text
flutter analyze
flutter test                       # codec, merge (randomised), engine with FakeStore, migration 2→3, screens
dart run tool/check_licenses.dart
```

Expected: everything passes. The merge tests run with several simulated devices in random orders. The engine tests show that every write reaching `FakeStore` went through the codec, report the compressed and uncompressed sizes for 1,000 items (at most one third), and show that a sync with no change writes nothing.

## On the phones

1. **Consent** (User Story 1):
   - Fresh install: no account question appears.
   - Record an item: the offer appears once.
   - "Not now": nothing is sent, and connecting is still possible from Settings.
   - Connect from Settings: it shows the account and the last sync time.
2. **Compression** (SC-001):
   - With 50 items synced, check the size of the app's hidden data in Google Drive (Settings → Manage apps → Where Is That).
   - The engine log in a debug build lists each upload with its compressed size.
3. **Reinstall** (User Story 2):
   - Uninstall, reinstall, record one new item, then connect.
   - All 50 items come back with their paths and placeholders, along with the new item. Deleted items do not come back.
4. **Two phones** (User Story 3):
   - Connect both phones, then put both in airplane mode.
   - On phone A, add an item, rename a place and rename item X. On phone B, move item X, delete item Y and remove a place that holds an item.
   - Turn the network back on and open both apps, twice.
   - Both phones show the same data. X has A's name in B's place, Y is gone, and the items of the removed place have moved up.
5. **Problems** (User Story 5):
   - Airplane mode, then Sync now: no error interrupts, and Settings shows "offline".
   - Remove the app's access in the Google account: a notice asks to sign in again, and local data is unchanged.
   - Kill the app during a sync: nothing is lost, and the next sync completes.
6. **Disconnect** (User Story 4):
   - Disconnect: the consequence is stated first.
   - Edit, then reconnect: the changes are sent, and the cloud copy was kept.
7. **Increments 1 and 2 still pass** in airplane mode (SC-007), within the same tap budgets (SC-010).

# Quickstart: Photo Sync checks

## Prerequisites

- The increment 3 setup, with cloud backup working on two Android phones signed in to the same account.
- Phone A holds at least 20 items with photos. Phone B is connected and shows their placeholders.
- A release build from CI or `flutter build apk --release`.

## Automated

From `app/`:

```text
flutter analyze
flutter test                       # photo sync with FakeStore, FakeDevice and a fake compressor; migration 3→4; screens
dart run tool/check_licenses.dart
```

Expected: everything passes. The tests show:
- that no photo is written while photo backup is off (SC-001);
- that every photo write went through the compressor, at the size limit (SC-002);
- that local photo files are byte-for-byte unchanged (SC-003);
- the fault cases (SC-007), and that a state sync is not delayed by a slow photo upload (SC-006).

A device test (`integration_test/photo_compress_test.dart`, run on a phone) compresses sample photos with the real plugin and checks the size bound and ratio.

## On the phones

1. **Off by default** (US1-1): with cloud backup on and photo backup never switched on, check in Drive (Settings → Manage apps → Where Is That) that the app's hidden data has not grown after several syncs.
2. **Switch on** (US1-2, SC-009):
   - In Settings on phone A, switch Photo backup on.
   - The confirmation shows an estimate, says photos are compressed, that every phone is affected, and Wi-Fi only.
   - Confirm: 2 taps in all.
3. **Upload on Wi-Fi only** (US1-3, US1-4):
   - On mobile data, Settings shows "waiting for Wi-Fi" and nothing is sent.
   - On Wi-Fi, the count of photos left goes down to "All photos backed up".
   - Note the time and the space used.
4. **Unchanged originals** (SC-003): before and after, copy one photo from the app folder with `adb` and compare checksums. They match.
5. **Second phone** (US2):
   - Phone B shows photo backup as on without any action.
   - Within a few minutes on Wi-Fi, the placeholders turn into photos.
   - Record a new item on A with both apps open: its photo appears on B within 2 minutes (SC-004).
   - Airplane mode on B: the photos stay.
6. **Reinstall** (US3): reinstall on B and connect. Items come back first, then the photos; nothing is uploaded again from B.
7. **Delete** (US5): delete an item on A and let undo pass. A day later, after a sync, its photo is gone from Drive and the space used has dropped.
8. **Switch off** (US4-3): the confirmation says every phone stops and the photos in Drive are kept. Then no new photo is sent from either phone, and the photos already fetched stay.
9. **Problems** (US6): turn off Wi-Fi during an upload, then turn it back on: the backup completes and no local photo is missing.
10. **Reinstall with photo backup off** (US3-4 to US3-6, FR-001, FR-022):
    - Switch photo backup off and uninstall at once. Reinstall and connect: photo backup is still off.
    - After the items come back, the home screen shows "Photos in Google Drive" with the number of photos and their size.
    - Tap **Download**: the photos arrive, photo backup stays off, and Settings shows the download until it ends. Drive gains no new photo.
    - Reinstall again and tap **No, thanks**: the placeholders stay and the card does not come back. Switching photo backup on brings the photos.

# Quickstart: Cloud Encryption checks

## Prerequisites

- Two Android phones (A and B) with the increment 5 build, both connected to the same Google account, in sync, with photo backup on and at least 20 items with photos.
- `adb` on the PC, to copy files and look at the app's Drive folder through a debug build if needed.
- A release build from CI or `flutter build apk --release`.

## Automated

From `app/`:

1. `flutter analyze` reports no issue.
2. `flutter test` passes with no network. It includes:
   - published test vectors for AES-256-GCM, Argon2id (RFC 9106) and HKDF (RFC 5869);
   - sealing round trips, and a tampered or moved file refused;
   - envelope unlock with the passphrase and with the recovery code, wrong secret refused;
   - multi-phone tests on `FakeStore`: switch on, second phone locked then unlocked, new phone with the recovery code, switch off, passphrase change, start over, two phones switching on offline;
   - fault tests: network cut, app closed and Drive full during a rewrite, damaged sealed file;
   - a scan of every byte that reaches `FakeStore` in `sealed` mode for known item and place names, which finds none (SC-001).
3. `flutter test integration_test/kdf_speed_test.dart` on a phone: one passphrase check takes between 0.5 and 2 seconds with the chosen parameters.
4. `flutter build apk --release`: version code 6.

## On the phones

1. **Switch on** (US1): on A, open Settings, then Encryption. A passphrase of 8 characters is refused with the reason. A good one, typed twice, shows the recovery code. Share it to a note. **Turn on** is enabled only after the tick. Settings shows "Encrypting: N files left", then on. Time it: under 2 minutes (SC-004).
2. **Second phone** (US2): B shows the notice "Enter your passphrase to keep syncing". Record an item on B: it works. Enter a wrong passphrase: refused. Enter the right one: B gets A's changes and A gets B's item. Close and reopen B: no question.
3. **Unreadable cloud** (SC-001): with a debug build, list the Drive folder; download one state file and one photo; neither opens as gzip or as an image.
4. **New phone** (US3): uninstall the app on B, reinstall, connect. The app asks for the passphrase or code. Enter the recovery code: items come back, then photos.
5. **Change passphrase** (US4): on A, change the passphrase. B keeps syncing without asking. Reinstall on B: the old passphrase is refused, the new one works.
6. **New recovery code** (US4-2): on A, get a new code. Reinstall on B: the old code is refused, the new one works.
7. **Switch off** (US5): on A, switch off. The warning names every phone, then asks for the passphrase. Settings shows "Decrypting: N files left", then off. B shows off without asking. Downloaded files open as gzip and JPEG again (SC-003).
8. **Faults** (US6): switch on again, and turn off Wi-Fi after a few photos; close the app; reopen on Wi-Fi: the rewrite completes. A new phone with the passphrase restores everything.
9. **Start over** (FR-009): on a reinstalled phone, choose **I have neither**. The warning says the old copy is lost. After a new passphrase, A asks for the new passphrase, then sends its items again.

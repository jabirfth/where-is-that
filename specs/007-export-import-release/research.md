# Research: Export and Import, Accessibility, Android Release

Checked on 2026-12-30. Versions are from pub.dev and the Google Play Console help.

## File format

- **Decision**: a single file in the app's own streamed format: magic `WITX`, a readable header, then entries (Data, Photos, End), each sealed when the file is protected ([data-model.md](./data-model.md)).
- **Rationale**:
  - The file can be several GB when photos are exported as kept. Entries are written and read one at a time, so memory stays at one photo.
  - It reuses what is tested already: the snapshot JSON and merge of increment 3, the photo compressor of increment 4, and the sealed format and Argon2id of increment 5.
  - It needs no new dependency.
  - The End entry with a count and a SHA-256 hash catches a file cut short while it was copied.
  - Nothing in it is specific to Android, so the iPhone version reads it in increment 7.
- **Alternatives**:
  - **ZIP (`archive` 4.7)**: the format is well known. But protecting it needs either ZIP encryption (ZipCrypto is weak; AES ZIP support varies) or sealing a whole stream, which loses entry-level checks. It also adds a dependency.
  - **One gzip JSON with base64 photos**: about a third larger, and it has to be held in memory.

## Photo choice

- **Decision**: `compressed` (default) uses the increment 4 compressor: 1600 px, JPEG, no EXIF. A photo already held as a compressed cloud copy is copied without compressing it again. `original` copies the photo file byte for byte.
- **Rationale**:
  - On the emulator, compressing one photo took 0.32 to 0.37 s ([docs/analysis/2026-12-30-emulator-integration-tests.md](../../docs/analysis/2026-12-30-emulator-integration-tests.md)).
  - A phone is slower, about 1 s per photo. So 200 compressed photos take about 3 minutes, while copying originals takes seconds. This is why SC-004 separates the two choices (spec, status line).
  - The compressed file is about 10 times smaller.
- **Size estimate** (FR-003):
  - `original`: the sum of the photo file sizes.
  - `compressed`: the size of the existing copies, plus 300 KB for each photo still to compress. The measured result is about 440 KB on synthetic noise, and less for real photos.
  - Add the gzip size of the Data entry. The summary rounds the total and calls it approximate.

## Protection

- **Decision**:
  - Argon2id with the standard costs of increment 5 and a random 16-byte salt per file gives a 32-byte file key.
  - Each entry is sealed with AES-256-GCM in the increment 5 sealed format, with a new seal kind `export`.
  - A `check` seal tells a wrong passphrase from a damaged file.
- **Rationale**:
  - The code and its published test vectors exist already.
  - One passphrase check takes 0.3 s on the emulator, and the 0.5 to 2 s target on a phone was met in increment 5.
  - Per-entry tags with the entry name in the associated data detect damage and swapped entries. The sealed End entry detects a file cut short.
- **Alternatives**:
  - **Reusing the cloud data key**: the owner chose an independent passphrase (spec, Clarifications Q2), and the file must open on an iPhone that has no cloud key.

## Saving and picking files

- **Decision**: `file_picker` 13.6.3 (MIT, published 2026-12-13) for both directions.
  - **Save to phone**: `saveFileFromStream(fileName, File.openRead(), mimeType)` writes through the system "create document" screen in chunks of up to 4 MiB. A file of any size therefore never sits in memory.
  - **Pick**: `pickFiles(type: FileType.any)` copies the chosen file into `cacheDir/file_picker`. The app reads it from there and deletes the copy after the import, successful or not.
  - **Share**: `share_plus` 13.3.1 (already a dependency) with the finished file.
- **Free space**: picking copies the file once, and an import also stages photos. So an import needs twice the file size free, plus the 50 MB margin. The app checks with `Device.freeBytes()` before starting, and says how much is needed.
- **Alternatives**:
  - **`flutter_file_dialog` 3.3.8 (BSD-3)**: it saves from a source path, but it would be a second package for something `file_picker` does.
  - **`file_saver` 0.9.1 (BSD-3)**: its native code seems to make a temporary copy first.
  - **`saf_stream` 4.1.0 (BSD-3)**: it writes into a folder, not through a "save as" screen.
  - **`shared_storage`**: discontinued.
  - **`file_picker.saveFile`**: it needs all the bytes in memory.
- **Licence**: `file_picker` and its federated Android package are MIT. Its Linux package brings `dbus`, under MPL-2.0. The licence check read that as AGPL, because the MPL text names the GPL as a possible secondary licence. The owner chose on 2026-12-30 to allow MPL-2.0: it is free, open source and file-level copyleft, not GPL. `tool/license_policy.dart` now allows it and ignores that sentence before looking for the GPL; 160 packages pass.

## Import against the sync

- **Decision**: the import runs inside `SyncEngine.exclusive`: it waits for a running sync and holds new ones off, then requests one sync.
- **Rationale**:
  - A sync reads the local snapshot, merges and applies it. An import landing between its read and its apply would be overwritten by the older merged rows.
  - Imported records then go to the cloud like any change: compressed, and sealed when encryption is on.
- **Photos**:
  - Imported photos are stored as the phone's own (`photoIsCopy = false`), so that photo backup uploads those the cloud lacks.
  - Photos the cloud already holds, by photo ID, are not sent again.

## Accessibility

- **Existing coverage**: since increment 1, `test/features/accessibility_test.dart` runs every screen in light and dark themes against the contrast, labelled-tap-target and Android tap-size guidelines. It also checks every screen at the largest text size on a small phone, and the photo and item-row descriptions.
- **Decision**:
  - Add the new export and import screens to the same checks.
  - Add announcements: export and import progress, results and errors use a polite live region, as the unlock screen does.
  - Count the add, find and move budgets in TalkBack actions in the owner checks.
- **Largest sizes**: Android 14 and later offer a font scale of up to 2.0, plus a display size setting. The tests use a 2.0 text scale on a 320 × 568 dp screen. The owner checks repeat this with the largest display size on the phone.
- **Manual check**: a TalkBack pass over every screen. The tests cannot judge reading order or whether labels make sense (quickstart).

## Google Play internal testing

- **Channel**: the internal testing track, up to 100 testers by email list. A release reaches testers within minutes, and internal tests may skip review ([Play help 9845334](https://support.google.com/googleplay/android-developer/answer/9845334)).
- **Before the first release**:
  - A Play Console developer account (25 USD once). New personal accounts must also verify a real Android device ([14316361](https://support.google.com/googleplay/android-developer/answer/14316361)).
  - A privacy policy link on a public, non-editable page, not a PDF ([10144311](https://support.google.com/googleplay/android-developer/answer/10144311)).
  - Internal-only apps are exempt from the Data safety form. The answers are still prepared for later: no data collected or shared.
- **Privacy policy page**:
  - Decision: `PRIVACY.md` at the repository root.
  - Its URL, served by GitHub Pages, is the policy link. No Google source confirms that a github.com markdown page is accepted. Pages gives a plain public page.
  - Turning Pages on changes the repository settings, so it is the owner's decision (task). If it stays off, the `github.com/.../blob/main/PRIVACY.md` page is tried.
- **Build**:
  - New apps must be Android App Bundles, and since 2026-08-31 new apps and updates must target API 36 ([11926878](https://support.google.com/googleplay/android-developer/answer/11926878)).
  - Flutter 3.50.3 already targets 36. The release is `flutter build appbundle --release`.
- **Signing**:
  - Decision: in Play App Signing, choose **Change key** and provide the project's permanent key (PEPK) before the first upload, rather than the 2026 default of Google-generated hybrid keys ([9842756](https://support.google.com/googleplay/android-developer/answer/9842756)).
  - Then APKs from CI and Play builds share one signature and update each other, as the README promises. The permanent key also serves as the upload key.
  - Hybrid signing is not available with an own key; the app does not need it.
  - This choice can be made only before open testing or production, so it is in the owner steps before the first upload.
- **Developer verification (2026)**: enforced since 2026-09-30 for installs from participating stores in a few regions. Apps distributed through Play are registered by Play. Sideloaded APKs are not affected yet; a global rollout is announced for 2027. Nothing is needed for internal testing.
- **Later**: production access for a new personal account needs a closed test with 12 testers for 14 days ([14151465](https://support.google.com/googleplay/android-developer/answer/14151465)). That is out of scope (spec, Assumptions).

## Version

`0.7.0+7`. The version code must grow with each upload to Play.

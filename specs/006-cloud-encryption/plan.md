# Implementation Plan: Cloud Encryption

**Branch**: `006-cloud-encryption` | **Date**: 2026-12-29 | **Spec**: [spec.md](./spec.md)

## Summary

The cloud copy is sealed file by file on the phone, after compression. The plain and sealed forms keep the same file names, and a 4-byte header tells them apart, so a phone reads both while the cloud is being rewritten.

- **Keys**: one random 256-bit data key per account seals every file with AES-256-GCM. A *key envelope* in the Drive folder holds the data key wrapped twice: under the passphrase (Argon2id) and under the recovery code (HKDF). Changing the passphrase or code rewrites the envelope, not the files. Each phone keeps the key in a *key ring* in the Android Keystore once the owner has entered the passphrase or code.
- **One choice for the account**: the mode (`plain`, `sealed`, `locked`) is derived at each sync from the envelopes and sealed *off markers*, which every phone can list. A phone without the key is `locked`: it keeps working offline, sends nothing, and asks for the passphrase.
- **Rewrite**: there is no rewrite log. At each sync, a phone holding the current key brings every file to the current form:
  - it writes its own state file in that form;
  - it merges and then deletes the other phones' state files left in an old form;
  - it rewrites photos in place, under Wi-Fi only.
  This is idempotent, so it resumes after any cut.
- **Type safety**: `CloudStore` accepts only `CloudBlob` and `CloudPhotoBlob`, built from the existing compressed types. Uncompressed data still cannot leave the phone, and compression always comes before sealing.
- **UI**: an Encryption section in Settings (switch, change passphrase, new recovery code), a recovery code screen with **Share** and an "I have saved it" tick, an unlock screen with **I have neither** (start over), and a home notice when the phone is locked.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**:
- New, all checked on 2026-12-29:
  - `hashlib` 4.2.6 (BSD-3): Argon2id and HKDF, pure Dart.
  - `cryptography` 2.9.0 (Apache-2.0): AES-256-GCM only.
  - `flutter_secure_storage` 11.2.0 (BSD-3): the key ring.
  - `share_plus` 13.3.1 (BSD-3): sharing the recovery code.
- Existing: `crypto`, `googleapis`, `drift`.
- Fallback if Argon2id is too slow on the phone: `serverpod_argon2` (BSD-3, native). Details in [research.md](./research.md).

**Storage**: no schema change (schema 4). In the cloud: sealed or plain `state-*` and `photo-*` files, `keys-<keyId>-<stamp>.json.gz` envelopes and `off-<keyId>.bin` markers ([data-model.md](./data-model.md)). On the phone: a key ring in secure storage, and `passphraseNeeded` and `rewriteLeft` in local settings.

**Testing**: `flutter_test`, using:
- Published vectors for AES-GCM, Argon2id and HKDF.
- An injected fast KDF profile.
- A `FakeKeyVault`.
- Multi-phone and fault tests on `FakeStore`.
- A byte scan of uploads for SC-001.
- `MockClient` tests for the Drive changes.
- An on-device KDF timing test, and the manual checks in [quickstart.md](./quickstart.md).

**Target Platform**: Android 7.0 (API 24) and later. iOS compiles; encryption is offered there in increment 7 with iCloud.

**Project Type**: mobile app

**Performance Goals**:
- One passphrase check takes 0.5 to 2 s on the phone, off the UI isolate.
- The state files of 1,000 items are rewritten within 1 minute (SC-005).
- Photos are rewritten at the pace of increment 4 transfers.
- Sealing adds 48 bytes per file (SC-006).

**Constraints**:
- Off by default, with consent first.
- Compression before encryption.
- No plain upload while `sealed` or `locked`.
- The passphrase and the code are never stored or logged.
- No error changes local data.
- Tap budgets unchanged.

**Scale/Scope**:
- 1 to 3 phones, up to a few thousand items and photos.
- New `lib/crypto/` and `lib/sync/encryption.dart`, changes to the codec, the cloud store, the engine and the photo sync, three new screens, and one Settings section.

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass. A locked phone keeps every local function, and screens never wait on unlocking or rewriting. |
| II. No server | Pass. Keys, envelopes and files stay on the phone and in the owner's Drive. |
| III. Consent | Pass. Encryption is a separate choice, off by default. Before activation the app states the unrecoverable-loss risk, and before switching off it states the loss of protection. Start over warns that the old copy is lost. |
| IV. Minimal interaction | Pass. Adding, finding and moving items are unchanged. Unlocking is one field and one tap from the notice. |
| V. Compact by default | Pass. Sealing wraps the gzip or JPEG output, and the types enforce that order. Unchanged data is not re-sent; the one-time rewrite is the only exception, and the spec allows it (FR-015). |
| VI. Test-first | Pass. Sealing, envelopes, KDF wiring, mode resolution, the rewrite and merge with sealed files all get failing tests first, including published vectors. |
| VII. Free and open source | Pass. The four new packages are BSD-3 or Apache-2.0. No GPL. |

Re-checked after the design: no violation. Principle V says "compression before encryption", and the sealed format seals the compressed bytes.

## Project Structure

### Documentation (this feature)

```text
specs/006-cloud-encryption/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/app-interfaces.md
├── quickstart.md
├── tasks.md                 # from /speckit-tasks
└── checklists/requirements.md
```

### Source Code (repository root)

```text
app/
├── pubspec.yaml                          # 0.6.0+6; + hashlib, cryptography, flutter_secure_storage, share_plus
├── lib/
│   ├── crypto/                           # new, test-first
│   │   ├── data_key.dart                 # DataKey, KeyId, KeyRing
│   │   ├── seal.dart                     # sealed file format, AES-256-GCM
│   │   ├── kdf.dart                      # Argon2id, HKDF, profiles
│   │   ├── key_envelope.dart             # passphrase and recovery slots
│   │   ├── recovery_code.dart            # generate, format, parse
│   │   └── key_vault.dart                # KeyVault, SecureKeyVault
│   ├── data/local_settings.dart          # + passphraseNeeded, rewriteLeft, uploadedHash with form
│   ├── sync/
│   │   ├── codec.dart                    # CloudBlob (plain or sealed)
│   │   ├── photo_codec.dart              # CloudPhotoBlob
│   │   ├── cloud_store.dart              # keyId on CloudFile and CloudPhoto, replace-in-place photos
│   │   ├── drive_store.dart              # property k, keys-/off- listing, update in place
│   │   ├── encryption.dart               # new: mode, switch on/off, unlock, change, start over
│   │   ├── sync_engine.dart              # locked: nothing sent; rewrite of state files
│   │   └── photo_sync.dart               # seal, open, rewrite in place
│   ├── features/
│   │   ├── settings/encryption_section.dart     # new
│   │   ├── encryption/passphrase_screen.dart    # new: choose or change
│   │   ├── encryption/recovery_code_screen.dart # new: show, Share, tick
│   │   ├── encryption/unlock_screen.dart        # new: passphrase or code, I have neither
│   │   └── home/sync_notice.dart                # + passphraseNeeded
│   └── l10n/app_en.arb
├── integration_test/kdf_speed_test.dart  # Argon2id timing on a phone
└── test/
    ├── crypto/    # vectors, seal, envelope, recovery code, key ring
    ├── sync/      # encryption modes, rewrite, multi-phone, faults, upload byte scan, drive_store
    ├── features/  # encryption screens, notice, accessibility
    └── support/   # FakeKeyVault, fast KDF, FakeStore keyId and replace-in-place
```

**Structure Decision**: one Flutter app, as before. All cryptography lives in `lib/crypto/`, with no Flutter dependency apart from `key_vault.dart`, so it is unit-tested in isolation. Only `drive_store.dart` knows about Drive properties.

## Order of work

1. **Crypto primitives, test-first**: vectors first, then the seal format, the KDF profiles, the recovery code, the envelope and the key ring. Then measure Argon2id on the phone, and switch to the native fallback if it is too slow.
2. **Typed blobs and the cloud store**: `CloudBlob`, `CloudPhotoBlob`, `keyId`, replace in place, the Drive property `k`, and listing of envelopes and markers. Behaviour stays unchanged while the mode is `plain`.
3. **`Encryption` and the engine, test-first**: mode resolution, switch on, the locked phone, unlock, the state file rewrite, and the own file being missing. Then multi-phone tests and the SC-001 byte scan.
4. **Photos**: seal on send, open on fetch, rewrite in place under Wi-Fi only, progress.
5. **Switch off, change passphrase, new code, start over**: each with its tests, including the two-phones-offline conflict.
6. **Faults**: cut rewrite, Drive full, damaged sealed file, wrong secret, key ring read failure.
7. **UI**: Settings section, the three screens, the notice, translations, accessibility.
8. Docs, release APK (version 0.6.0+6), CI, then the phone checks.

## Complexity Tracking

No constitution violation to justify.

# Research: Cloud Encryption

Package facts were checked on pub.dev and GitHub on 2026-12-29.

## Algorithms

- **Decision**: AES-256-GCM for files and for wrapping the data key, with a 96-bit random nonce per file. Argon2id for the passphrase. HKDF-SHA256 for the recovery code.
- **Rationale**: the delivery plan already names AES-256-GCM and Argon2id. GCM authenticates as well as encrypts, so a damaged or altered file is refused (FR-004). Argon2id is the current recommendation for passphrases. The recovery code has 128 random bits, so a fast KDF is enough for it.
- **Alternatives**: ChaCha20-Poly1305 has the same guarantees and is faster in pure Dart, but it is not the plan's choice and is not faster on phones with AES instructions once native code is used. PBKDF2 is weaker against GPU guessing.
- **Nonces**: random 96-bit nonces are safe far beyond the few hundred thousand files one account will ever seal.

## Argon2id parameters

- **Decision**: memory 19,456 KiB (19 MiB), 2 iterations, parallelism 1, which is the OWASP baseline. The parameters are stored in the envelope, so they can be raised later; anything below this floor is refused when read.
- **Rationale**: the spec wants each attempt to take about one second. Pure Dart Argon2id at these parameters takes about 0.2 s AOT on a desktop. No phone figure was found, so `integration_test/kdf_speed_test.dart` measures it on the owner's phone (quickstart, automated step 3). If one check takes more than 2 s, the implementation switches to a native Argon2id (below) before release.

## Packages

| Need | Choice | Licence | Notes |
|---|---|---|---|
| Argon2id, HKDF | `hashlib` 4.2.6 | BSD-3 | Pure Dart, active (release 2026-12-26). Runs in `runApart`. |
| AES-256-GCM | `cryptography` 2.9.0 | Apache-2.0 | `AesGcm.with256bits()` in pure Dart. Its Argon2id is **not** used: open issue 177 reports a crash in its isolate-based Argon2id. |
| Key storage | `flutter_secure_storage` 11.2.0 | BSD-3 | Android Keystore-wrapped AES-GCM. Used with `resetOnError: false`. |
| Share the recovery code | `share_plus` 13.3.1 | BSD-3 | Already planned for increment 6. |

Alternatives considered:
- `cryptography_flutter` 2.3.4 (native AES-GCM): no commits since 2025-11 and open Android Gradle Plugin 9 issues. Not needed while pure-Dart AES-GCM is fast enough for photos of about 350 KB.
- `serverpod_argon2` 0.1.0 (native, BSD-3, about 46 ms on a desktop): too new to be the first choice. It is the fallback if the phone measurement fails.
- `sodium` 4.1 (libsodium): builds from source and needs bash and make on Windows, which complicates the toolchain.
- `pointycastle`: works, but has no advantage over the two packages above.

## Key storage on the phone

- **Decision**: the key ring is kept in `flutter_secure_storage`. Any read failure is treated as "no key": the phone becomes `locked` and asks for the passphrase. The data is never wiped.
- **Rationale**: known issues (1298: a transient Keystore error replaces the key) can lose the stored entry. Here that costs only one more passphrase entry, because the cloud envelope is the durable copy. App backup is already off (`allowBackup="false"`), which avoids the restore-without-key problem.

## Where the key and the form are signalled

- **Decision**: the mode is derived from the files every phone can list: key envelopes `keys-<keyId>-<stamp>.json.gz` and sealed off markers `off-<keyId>.bin`. It is not taken from the increment 4 shared settings.
- **Rationale**: a phone without the key cannot read the state files that carry shared settings, so it would never learn that it must stop uploading plain data. The envelope is plain but holds only wrapped keys. The off marker is sealed, so someone with write access to the Drive folder cannot switch the phones to plain by planting a file.
- **Latest change wins** (spec FR-001): between envelopes, the higher `createdAt` stamp. An off marker counts only when it opens with that key and is later than its envelope.
- **Known limit**: someone with write access to the Drive folder can plant an envelope with a later stamp. The phones then ask for a passphrase and stop syncing. This loses no data, because their own data stays on the phones, but it blocks sync until the owner starts over. The same person could already delete every file, so this adds no new risk.

## Rewrite

- **Decision**: there is no rewrite log. Any phone that holds the current key brings every file to the current form at each sync. Each phone writes only its own state file. Other phones' files in an old form are merged when readable, then deleted. Photos are rewritten in place.
- **Rationale**: the rewrite is stateless and idempotent, so it resumes after any cut. It also finishes even if the phone that switched is lost. Deleting another phone's state file loses nothing, because that phone writes it again from its local data. This replaces the spec assumption that only the switching phone rewrites, which was weaker.
- **Own file missing**: the engine now writes its own file again when it is missing from the listing, even if the local hash is unchanged. In increment 4 it only checked the hash.
- **Photos sealed with an unknown key** are never deleted, except by start over, because they may be the only copy.

## Revoking an old passphrase or recovery code

- **Decision**: a change writes a new envelope file, then deletes the old one, so Drive keeps no revision of it.
- **Limit, stated in Settings help**: anyone who already copied the old envelope *and* knows the old passphrase or code can still unwrap the same data key. To lock out such a person, the owner switches encryption off and on again, which makes a new key. The spec's FR-010 holds for the cloud as stored.

## File format

See [data-model.md](./data-model.md).
- **Magic**: `WIT1` cannot be confused with gzip (`1F 8B`) or JPEG (`FF D8`), so plain and sealed files share their names and a phone can read both during a rewrite.
- **Overhead**: 48 bytes per file. A state file of 1,000 items is about 50 KB compressed, so 0.1%. A tiny file of a few items can exceed 1%, so SC-006 now reads "at most 1% or 64 bytes larger, whichever is greater".

## Testing

- **Test vectors**: RFC 9106 for Argon2id, RFC 5869 for HKDF, and the NIST GCM vectors (McGrew and Viega) for AES-256-GCM.
- **Unit tests**: a fast KDF profile, injected, keeps the suite quick.
- **SC-001**: a byte scan of everything written to `FakeStore` in `sealed` mode.
- **Faults**: `FakeStore` already injects offline, Drive full and cut uploads.

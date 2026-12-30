# Interfaces: Cloud Encryption

Signatures are indicative; names may change in implementation, behaviour may not.

## Crypto (`lib/crypto/`, new, written test-first)

```dart
/// A data key: 32 random bytes and its 16-byte random identity.
final class DataKey { final KeyId id; /* bytes kept private */ }

/// The keys this phone holds for the account; one is current.
class KeyRing { DataKey? get current; DataKey? byId(KeyId id); }

/// Seals and opens cloud files (data-model.md, "Sealed file").
abstract final class Seal {
  static bool isSealed(Uint8List bytes);
  static KeyId? keyIdOf(Uint8List bytes);           // null when plain
  static Future<Uint8List> seal(Uint8List plain, DataKey key, SealKind kind, String name);
  /// Throws MissingKey(keyId) when the ring lacks the key, DamagedFile when the tag fails.
  static Future<Uint8List> open(Uint8List sealed, KeyRing ring, SealKind kind, String name);
}
enum SealKind { state, photo, off }

/// Passphrase and recovery slots around a data key (data-model.md, "Key envelope").
class KeyEnvelope {
  static Future<(KeyEnvelope, DataKey, RecoveryCode)> create(String passphrase, {required int stamp});
  Future<DataKey> unlock(Secret secret);             // throws WrongSecret
  Future<KeyEnvelope> withPassphrase(String passphrase, {required int stamp});
  Future<(KeyEnvelope, RecoveryCode)> withNewRecoveryCode({required int stamp});
  Map<String, Object?> toJson(); factory KeyEnvelope.fromJson(Map<String, Object?>);  // refuses weak KDF parameters
}
sealed class Secret { Passphrase(String) | RecoveryCode(String) }

/// The phone's secure storage for the key ring.
abstract interface class KeyVault {
  Future<KeyRing> read(String account);
  Future<void> write(String account, KeyRing ring);
  Future<void> clear(String account);
}
```

- `Kdf` (Argon2id, HKDF) is injected, so unit tests use low parameters and an on-device test measures the real ones.
- Slow work (Argon2id, sealing large photos) runs off the UI isolate.

## Codec and CloudStore (changed)

- `CloudStore.write(String name, CloudBlob blob)`: `CloudBlob` can be made only from a `CompressedBlob`, either plain or sealed. A file can still never leave the phone uncompressed (constitution V), and while the mode is `sealed` the engine makes only sealed blobs (FR-003).
- `writePhoto(String photoId, CloudPhotoBlob photo)`: made only from a `CompressedPhoto`, plain or sealed. It creates the photo, or replaces it in place when it exists, keeping Drive's `createdTime` so the 24-hour clean-up rule of increment 4 is unchanged.
- `CloudFile` and `CloudPhoto` gain `keyId` (from the Drive property `k`; null when plain).
- `list()` also returns `keys-*` and `off-*` files.
- A sealed photo carries no `sha256` property: the GCM tag replaces it. A plain photo keeps it as in increment 4.

## Encryption (`lib/sync/encryption.dart`, new)

```dart
class Encryption {
  ValueListenable<EncryptionStatus> get status;   // mode (plain/sealed/locked), holdsKey, rewriteLeft, photosWaitingForWifi
  /// Reads envelopes and markers; called by SyncEngine at the start of each sync.
  Future<AccountMode> resolve(CloudStore store, List<CloudFile> files);

  /// Switch on: nothing is written until [commit].
  Future<PendingKey> prepare(String passphrase);   // checks strength, derives, returns the recovery code to show
  Future<void> commit(PendingKey pending);         // writes the envelope, stores the key, starts the sync

  Future<void> unlock(Secret secret);              // locked → sealed; throws WrongSecret
  Future<void> switchOff(Secret secret);           // writes the off marker, starts the sync
  Future<void> changePassphrase(Secret current, String passphrase);
  Future<RecoveryCode> newRecoveryCode(String passphrase);
  Future<PendingKey> startOver(String passphrase); // FR-009; commit deletes every file of the old key

  /// Called by SyncEngine before listing: writes pendingEnvelope, if any, then clears it.
  Future<void> flushPending(CloudStore store);
}
```

- `commit` of a switch-on works offline: the envelope is kept in `pendingEnvelope` and written by `flushPending` at the next sync (data-model.md, "Switching on while offline").
- `switchOff`, `changePassphrase`, `newRecoveryCode` and the `commit` of `startOver` need a connection. Offline they throw `CloudFailure(offline)` and change nothing in the store, the vault or local settings.
- `changePassphrase` and `newRecoveryCode` keep the envelope's `createdAt` and write a new revision.

## SyncEngine (changed)

Each sync:
1. `Encryption.flushPending`, then list, then `Encryption.resolve`.
2. `locked`: set `SyncProblem.passphraseNeeded`, write and delete nothing, skip the photo pass. Local data is untouched.
3. Otherwise, read and merge the files it can open, as before, opening sealed ones with the ring. A file sealed with a key not in the ring is skipped and does not count as damaged.
4. Write its own file in the current form when it changed, is missing, or is out of form.
5. Delete the other phones' state files that are out of form (data-model.md, "Rewrite").
6. Start `PhotoSync`, which seals, opens and rewrites photos for the current mode.

## PhotoSync (changed)

- Send: compress, then seal in `sealed` mode.
- Fetch: open sealed photos with the ring, then check the JPEG. A photo sealed with an unknown key is not fetched and not counted as damaged.
- Rewrite: photos out of form are rewritten in place, after sending and fetching, one at a time, under the Wi-Fi only choice. `PhotoStatus` gains `toRewrite`.
- Clean-up of unneeded photos works as before, in any form.

## SyncScheduler

Unchanged. Switching on or off, unlocking and changing a secret call `syncNow`, as the photo backup switch does.

## Settings screen (changed)

An **Encryption** section, under Photo backup, shown only when cloud backup is connected:

- A switch. Switching on opens: passphrase twice, with a show toggle and the reason for a refusal; then the recovery code, in groups, with **Share** and the warning; then the "I have saved it" tick, which enables **Turn on**.
- State lines: on or off; "Your passphrase is needed on this phone" when locked; "Encrypting: N files left" or "Decrypting: N files left"; "Some photos wait for Wi-Fi".
- When on: **Change passphrase** (current passphrase or recovery code, then the new one twice) and **New recovery code** (passphrase, then the code screen).
- Switching off opens a confirmation that states the consequence and every phone, and asks for the passphrase or recovery code.

## Unlock screen (new)

Reached from the home notice and from Settings when locked. It has one field that accepts the passphrase or the recovery code, a show toggle, and **Unlock**. A wrong entry shows "This passphrase or code does not open your backup". **I have neither** opens the start-over warning, then the switch-on steps with a new passphrase.

## Home notice (changed)

`SyncNotice` shows "Enter your passphrase to keep syncing" for `passphraseNeeded`; a tap opens the unlock screen.

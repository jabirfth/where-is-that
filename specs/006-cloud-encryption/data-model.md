# Data Model: Cloud Encryption

No database schema change: the local database stays at schema 4. What changes is the cloud folder, a few local settings, and one secret kept in the phone's secure storage.

## Cloud folder (`appDataFolder`)

| File | Content | Written by |
|---|---|---|
| `state-<deviceId>.json.gz` | The phone's state file, plain (gzip) or sealed (see below). Same name in both forms. | Its own phone; deleted by any phone holding the current key when it is in an old form. |
| `photo-<photoId>.jpg` | A compressed photo, plain JPEG or sealed. Same name in both forms. | Any phone; rewritten in place by any phone holding the current key. |
| `keys-<keyId>-<stamp>.json.gz` | Key envelope (below), gzip of canonical JSON, never sealed. For one key, the highest stamp wins. | The phone that creates the key, or changes the passphrase or recovery code. |
| `off-<keyId>.bin` | Off marker (below), sealed with the key it names. | The phone that switches encryption off. |

Every file carries the Drive property `k` = `keyId` when sealed, and no `k` when plain, so a listing tells the form of each file without downloading it. The property is a hint for progress only: the form that counts is the one read from the bytes.

## Sealed file

```text
offset  size  field
0       4     magic "WIT1"  (gzip starts with 1F 8B, a JPEG with FF D8: no clash)
4       16    keyId (random, raw bytes)
20      12    nonce (random)
32      n     AES-256-GCM ciphertext of the plain bytes (gzip or JPEG)
32+n    16    tag (GCM)
```

- Overhead: 48 bytes per file.
- Associated data (`SealedFile.associatedData`), checked by GCM: `"wit1:" + kind + ":" + name`, where `kind` is `state`, `photo` or `off`, and `name` is the file name or photo ID. A file moved to another name fails to open.
- What is sealed is the exact plain form of increment 4: the gzip of the state file, the JPEG of the photo. Compression always comes first.

## Key envelope (`keys-<keyId>-<stamp>.json.gz`)

```json
{
  "format": 1,
  "keyId": "<base64url, 16 bytes>",
  "createdAt": 1767000000000,
  "passphrase": {
    "kdf": "argon2id", "memoryKiB": 19456, "iterations": 2, "parallelism": 1,
    "salt": "<16 bytes>", "nonce": "<12 bytes>", "wrapped": "<32-byte key + 16-byte tag>"
  },
  "recovery": {
    "kdf": "hkdf-sha256", "salt": "<16 bytes>", "nonce": "<12 bytes>", "wrapped": "<48 bytes>"
  }
}
```

- `createdAt` is a hybrid-clock stamp, as in the state files, taken when the key is created (switch on or start over). It never changes afterwards: a new passphrase or recovery code keeps it. Of two keys, the one with the later `createdAt` is the current key. A passphrase or code change therefore never outranks a later switch-on from another phone (FR-001).
- `<stamp>` in the file name is the revision of the envelope: a new hybrid-clock stamp each time the envelope is written. Of two envelopes of the same key, the highest stamp is used.
- `wrapped` is the data key sealed with AES-256-GCM under the key derived from the passphrase or the recovery code. The associated data is `"wit1:key:" + keyId + ":" + slot`. A wrong passphrase fails the tag check: that is how it is detected.
- Key derivation, the same on every phone:
  - `KeyEnvelope.passphrase` derives a 32-byte key with Argon2id over the passphrase bytes (`Passphrase.bytes`), the slot's `salt` and the slot's parameters.
  - `KeyEnvelope.recovery.info` derives a 32-byte key with HKDF-SHA256 from:
    - IKM: the 16 raw bytes of the decoded recovery code (`RecoveryCode.bits`), not its text;
    - salt: the slot's `salt`;
    - info: the ASCII bytes of `"wit1:recovery:" + keyId`, where `keyId` is the envelope's base64url text.

    The info string is fixed by the format, not stored in the envelope. Binding it to `keyId` means a code never derives the same key for two envelopes.
- The KDF parameters are read from the envelope, so they can be raised later. Parameters below the floor (19,456 KiB, 2 iterations) are refused.
- Changing the passphrase or the recovery code replaces one slot and writes the envelope as a new file with a new stamp; the older file is then deleted, so that Drive keeps no revision holding the old slot. Until the deletion, both files open the same data key.

## Off marker (`off-<keyId>.bin`)

Sealed with the key it names. The plain content is canonical JSON `{"keyId": "...", "offAt": <stamp>}`, gzipped. Only a phone holding that key can read it, so no one without the key can switch a phone's encryption off.

- The marker is valid when it opens with that key and its `offAt` is later than the `createdAt` of the key's envelope. A passphrase change made after the switch-off keeps `createdAt`, so it does not cancel the switch-off.
- The marker holds no user data. It stays after the rewrite to plain, so that a phone that writes a late envelope revision for K (for example a passphrase change cut mid-way) still resolves `plain`. It is deleted when a new key is created. A phone on increment 4 ignores it, because it lists only `state-` and `photo-` files.

## Account mode (derived on every sync, never stored as truth)

From the listing and the files this phone can open. "The latest envelope" means the highest revision of the key with the latest `createdAt`.

| Mode | When |
|---|---|
| `plain` | No envelope in the folder, or the latest envelope has a valid off marker this phone can read. |
| `sealed(K)` | The latest envelope is for key K, this phone holds K, and K has no valid off marker. |
| `locked(K)` | The latest envelope is for key K and this phone does not hold K (new phone, reinstall, or K replaced since). |

Increment 4's shared setting is not used for this. Phones that lack the key cannot read the state files that carry shared settings, so the envelopes and markers, which every phone can list, are the only common ground.

Transitions:

```text
plain ──switch on (A)──▶ sealed(K)          A writes the envelope of K first, then seals everything.
                                            Offline: A keeps the envelope in pendingEnvelope and writes it
                                            at the start of its next sync, before listing.
sealed(K) ──switch off (A)──▶ plain         A writes off-K, then opens everything, then deletes the envelope of K.
sealed(K) ──new passphrase/code──▶ sealed(K)   envelope of K replaced; data key unchanged.
locked(K) ──passphrase or code──▶ sealed(K)
locked(K) ──start over (FR-009)──▶ sealed(K2)  envelope of K2 written, every K file deleted.
sealed(K) ──another phone switched on later──▶ locked(K2)
```

**Switching on while offline** (edge case "two phones offline"): `commit` succeeds without a connection.
- The envelope, with `createdAt` taken at commit time, is kept in `pendingEnvelope`. The key is added to the ring.
- Drive is unchanged until the next sync. That sync first writes the pending envelope, clears `pendingEnvelope`, then lists and resolves as usual, so the later `createdAt` wins.
- If the write fails, `pendingEnvelope` is kept and the next sync tries again.
- Every other action that writes an envelope or a marker needs a connection: change passphrase, new recovery code, switch off, and start over. Offline, it fails with the offline message and changes nothing.

## Rewrite (FR-005)

There is no stored progress. A file is *out of form* when its form does not match the mode: plain in `sealed(K)`, sealed with another key in `sealed(K)`, sealed in `plain`. Each sync of a phone that is not `locked`:

1. **State files** (`Rewrite.stateFiles`): its own file is written in the current form if it is missing or out of form. Other phones' files that are out of form are read when possible and merged, then deleted. Their phones still hold that data locally and write it again in the current form at their next sync.
2. **Photos** (`Rewrite.photos`): each photo out of form is read, opened if sealed, checked, sealed or left plain as the mode requires, and written again in place under the same name. This follows the Wi-Fi only choice, one photo at a time, like other photo transfers. A photo sealed with a key this phone does not hold is left as it is: it may be the only copy, and a phone holding that key rewrites it. Such photos are deleted only by "start over" (FR-009), whose warning covers them.
3. **Envelopes and markers** (`Rewrite.envelopes`): in `sealed(K)`, envelopes and markers of other keys are deleted. In `plain`, once no file is sealed any more, every envelope revision of K is deleted; `off-K` stays until a new key is created (see "Off marker").
4. **Key ring** (`Rewrite.keyRing`): at the end of a sync that left `rewriteLeft` at 0, every key in the ring other than the current one is dropped when no listed file uses it. A file uses a key when its `k` property, its envelope or its marker names it. In `plain` there is no current key, so `K` stays as long as `off-K` exists.

The rewrite is idempotent and runs on any phone in the mode, so it resumes after any cut and finishes even if the phone that switched is lost.

## Local settings (`LocalSettings` table, not synced)

| Key | Meaning |
|---|---|
| `problem` | Adds `passphraseNeeded` to `SyncProblem`: the account is `locked` for this phone. |
| `rewriteLeft` | Files out of form at the last sync, for Settings. |
| `uploadedHash` | Now stored as `<keyId or "plain">:<hash>`, so a change of form forces a new upload. |
| `pendingEnvelope` | The envelope JSON of a key committed while offline, written to Drive at the next sync; empty otherwise. It holds only wrapped keys. |

## Secure storage (phone keystore)

| Entry | Content |
|---|---|
| `keyRing:<account email hash>` | The keys this phone has held for the account, each a `keyId` and its 32-byte data key, the current one marked. |

- A key is added when the owner unlocks or creates it. Older keys stay in the ring so that the phone can still open, and rewrite, files left in an older form; a key is dropped once no file in the cloud uses it (`Rewrite.keyRing`). The whole ring is deleted when the phone disconnects or the account changes.
- Android backup is already off for the app (`allowBackup="false"`), so a reinstall starts without it.
- The passphrase and the recovery code are never stored.

## Validation rules

- Passphrase:
  - `Passphrase.minLength`: at least 12 characters after trimming outer spaces.
  - `Passphrase.bytes`: the exact UTF-8 bytes are used, with no case folding.
- Recovery code:
  - `RecoveryCode.bits`: 128 random bits.
  - `RecoveryCode.alphabet`: 26 Crockford base32 characters, shown in groups of 4.
  - `RecoveryCode.input`: on input, spaces, dashes and case are ignored, and `O`/`I`/`L` are read as `0`/`1`/`1`.
- A sealed file whose tag check fails is *damaged*. It is never merged or shown, and the existing `damagedFile` and `damagedPhoto` problems report it.

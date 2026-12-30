# Data Model: Export and Import

No database change (schema 4). The export file is the new data. Items, places and their stamps are the records of the sync file of increment 3 ([specs/004-cloud-sync/data-model.md](../004-cloud-sync/data-model.md), "Sync file"), so export and import reuse its encoding and its merge rules.

## Export file

One file, named `where-is-that-YYYY-MM-DD.wit` by default. The app recognises it by its first bytes, never by its name (spec, Edge Cases).

### Layout

All integers are unsigned and big-endian.

```text
magic      4 bytes   "WITX"
format     1 byte    1
header     u32 length, then that many bytes: gzip of the Header JSON (never sealed)
entries    one Data entry, then one Photo entry per photo, then one End entry
```

Each entry:

```text
kind       1 byte    1 = Data, 2 = Photo, 3 = End
length     u32       length of body
body       bytes     plain, or sealed when the file is protected (see Protection)
```

- Entries are written and read one at a time, so a file of any size never has to be held in memory. One photo, about 10 MB at most, is the largest piece in memory.
- Any other `kind`, a `length` past the end of the file, or bytes after the End entry make the file **damaged**.

### Header (JSON, gzip, always readable)

| Field | Type | Rule |
|---|---|---|
| `format` | int | 1. A larger value means a newer app: refused with "update the app" (FR-012). |
| `madeAt` | int | UTC milliseconds when the export started. Shown in the import summary. |
| `appVersion` | string | For example `0.7.0`. Informational only. |
| `photos` | string | `compressed` or `original`: the owner's choice (FR-004). |
| `protection` | object or null | null when not protected. Otherwise `{kdf, salt, keyId, check}`, see Protection. |

The header holds no item or place name, and no count. A protected file therefore shows only its date and that it is protected before the passphrase is entered.

### Data entry

The body is gzip of this JSON, sealed when the file is protected:

| Field | Type | Rule |
|---|---|---|
| `places` | list | `PlaceRecord` JSON, exactly as in the sync file, deletions included. |
| `items` | list | `ItemRecord` JSON as in the sync file. A deleted item is written as a final delete (`ItemRecord.purged`): id and deletion stamp only, no name or photo. |
| `photos` | list | `{id, size, sha256, ext}` for each Photo entry that follows, in order. `ext` is the photo file extension, `.jpg` for compressed photos. |
| `missingPhotos` | int | Live items whose photo file is missing on the exporting phone (spec, Edge Cases). |

- The counts in the summary (items, places, photos) are worked out from this entry: live items, live places, and `photos.length`.
- Shared settings, device-only settings, the account, the key ring and the sync bookkeeping are never written (spec, Assumptions).

### Photo entry

```text
idLength   1 byte
id         idLength bytes, ASCII: the photo ID (as ItemRecord.photo)
bytes      the photo: plain, or sealed when protected
```

- `compressed`: the JPEG made by the photo compressor of increment 4 (at most 1600 px, no EXIF). A photo already held as a compressed cloud copy (`photoIsCopy`) is copied as it is, not compressed again.
- `original`: the photo file as kept on the phone, byte for byte.
- On import, the bytes must match the `size` and `sha256` listed in the Data entry.

### End entry

The body is JSON, sealed when the file is protected: `{"entries": n, "sha256": "<hex>"}`.

- `n` is the number of Photo entries.
- `sha256` covers every byte of the file before the End entry.
- A file without an End entry, or whose count or hash does not match, is **damaged**. This catches a file cut short while being copied (US6).

### Protection

When the owner protects the file, every entry body is sealed with the sealed format of increment 5 (`"WIT1"` | keyId | nonce | AES-256-GCM ciphertext | tag; [specs/006-cloud-encryption/data-model.md](../006-cloud-encryption/data-model.md)).

- **Key**: the file key is Argon2id of the passphrase with the header's `salt` (16 random bytes) and its `kdf` costs. The standard costs are those of increment 5 (19456 KiB, 2 passes, 1 lane). The output is 32 bytes. The `keyId` (16 random bytes) is new for each file.
- **Associated data**: a new seal kind, `export`. The name is `data`, `photo:<id>`, `end` or `check`, so an entry cannot be moved or swapped without failing its check.
- **check**: the seal of an empty body with the name `check`. It tells a wrong passphrase ("does not open this file") from a damaged file.
- **Passphrase rule**: the same as for encryption, at least 12 characters (`Passphrase.strong`). The passphrase is never stored or logged. It has no link to the cloud encryption passphrase.
- **Overhead**: 48 bytes per entry.

### Validation on import (FR-012)

| Problem | Detected by | Result |
|---|---|---|
| Not an export | magic is not `WITX` | "This is not a Where Is That export." |
| Newer version | `format` > 1 in either place | "Update the app to import this file." |
| Wrong passphrase | `check` does not open | "This passphrase does not open this file." The owner can try again. |
| Damaged or cut short | bad gzip or JSON, unknown entry, length past the end, a seal failing, photo hash or size mismatch, End entry missing or wrong | "This file is damaged." |

Every check runs before anything changes on the phone.

## Import summary

What the import screen shows before the owner confirms (FR-008), from the header and the Data entry:

- **Made on**: `madeAt`, in local time.
- **Contents**: live items, live places, photos, and the photo choice.
- **Protected**: shown from the header alone, before the passphrase.
- **On a phone with data**: how many items and places exist on both sides. For those, the most recent change wins (US2-3).

## Export job and import job

These live in memory only; nothing is stored.

| State | Export | Import |
|---|---|---|
| `preparing` | counts and estimated size | reading the header and Data entry, summary |
| `running` | entries written / total, cancellable | checking the whole file, then saving photos, then one database transaction |
| `done` | file ready to share or save | counts of records added or changed |
| `failed` | reason (no space, a photo unreadable, …) | reason (table above, no space) |
| `cancelled` | partial file deleted | nothing changed |

**Export**:
- The file is written as `exports/.partial-<uuid>` in the app's cache, and renamed to its final name only after the End entry is written (FR-007).
- A cancel or failure deletes the partial file.
- At each start-up, the app deletes `exports/` files older than one day, partial or not.

**Import**:
- Pass 1 reads the header and the Data entry and builds the summary.
- Pass 2 runs on confirm. It checks every entry and writes each photo to `imports/<id>.tmp` in the app's cache. It stops at the first problem and then deletes everything in `imports/`.
- Only after the whole file has passed:
  - each photo whose item has no local photo file is stored in the photo store;
  - then one database transaction merges `[local snapshot, file snapshot]` with the sync merge and applies it, and attaches the stored photos.
- If the app is killed between the photos and the transaction, the stored photos are not referenced. The start-up clean-up of increment 4 (`removeAllExcept`) removes them, so the phone holds exactly what it had (FR-011).

## Import rules

- **Merge**: the import uses `merge` of [specs/004-cloud-sync/data-model.md](../004-cloud-sync/data-model.md), "Merge rules", unchanged.
  - The later stamp wins per field.
  - A deletion wins only over older details.
  - Rule 4 repairs leave no item under a removed place.
  - Merging the same file again changes nothing, so a second import duplicates nothing (FR-010).
  - On a phone without data, the result equals the file's records, so the data is identical (FR-009).
- **Stamps**: imported records keep their stamps. The phone's stamp clock observes the largest one, as after a sync.
- **Photos**:
  - An imported photo is stored as the phone's own photo (`photoIsCopy = false`). With photo backup on, photo sync then uploads it if the cloud lacks it: an import onto an account that never held these photos backs them up. When the cloud already holds that photo ID, nothing is sent, as in increment 4.
  - An item that already has a local photo file keeps it.
- **Sync**: the import runs while no sync runs. The sync engine's exclusive section waits for a running sync and holds new ones off. Afterwards one sync is requested, so the imported records go to the cloud compressed, and sealed if encryption is on (FR-014).

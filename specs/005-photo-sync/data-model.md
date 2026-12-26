# Data Model: Photo Sync

Builds on the [increment 3 data model](../004-cloud-sync/data-model.md). Schema version 4.

## Local tables

### Items (changed)

| Column | Type | Rule |
|---|---|---|
| `photoIsCopy` | bool, default false | True when `photoFile` is a compressed copy fetched from the cloud, false when it is the photo taken on this phone. Device-only, never synced, no stamp. A copy is never uploaded. |

- `photoFile` (existing, device-only) is set when a fetch completes. Setting it does not change `updatedAt` or any stamp, because the item's synced details have not changed.
- Migration 3 → 4: `photoIsCopy = false` for every row. Before increment 4 no photo was ever fetched, so every local photo is an original.

### SharedSettings (new)

| Column | Type | Rule |
|---|---|---|
| `key` | text, primary key | `photoBackup` for now |
| `value` | text | `on` or `off` |
| `at` | int | Stamp of the last change, from the `StampClock` |

- No row means the default: photo backup off.
- Exported to and applied from the snapshot's `settings` list; the merge keeps the record with the larger `at` (ties: the greater value), as in increment 3.

### LocalSettings (new keys)

| Key | Value | Rule |
|---|---|---|
| `photoWifiOnly` | `true` / `false` | Default `true`. Device-only (clarification Q1). |
| `photoProblem` | a `PhotoProblem` name | The last photo problem, cleared when a photo transfer succeeds. |
| `photoCloudBytes` | int | Space used by photos at the last listing, for Settings when offline. |

## Cloud files

### `photo-<photoId>.jpg` (new)

- JPEG, longest side at most 1,600 px, quality 80, no EXIF, upright.
- Drive `appProperties`: `sha256` (hex of the file bytes) and `v` = `1`.
- Written once and never replaced. Deleted when it is no longer needed and older than 24 hours, or when it is damaged ([research.md](./research.md)).

### `state-<deviceId>.json.gz` (unchanged format 1)

- The `settings` list now carries `{"key": "photoBackup", "value": "on", "at": <stamp>}` when the setting has ever been changed.

## Derived state (not stored)

| Name | Definition |
|---|---|
| To send | Live items with `photoFile` set, `photoIsCopy` false and `photoId` not in the cloud listing. |
| To fetch | Live items with `photoId` set, `photoFile` null and `photoId` in the cloud listing. |
| Needed | Photo IDs of live items, plus those of items deleted less than 24 hours ago. |
| To delete in the cloud | Listed photos older than 24 hours whose ID is not needed. |
| Space used | Sum of the listed photo sizes. |

"Live" means not deleted. A deleted item waiting for its undo window keeps its photo in the cloud, but it is not sent or fetched.

## PhotoProblem

`offline`, `waitingForWifi`, `signInNeeded`, `driveFull`, `phoneFull`, `damagedPhoto`, `unknown`.

- `waitingForWifi` and `offline` need nothing from the owner, so the home screen shows no notice for them.
- `driveFull` and `signInNeeded` reuse the increment 3 notice.

## State transitions of one photo

```text
on phone A (original)      cloud                    on phone B
taken ───────────────► (to send) ── upload ──► stored ── fetch ──► copy (photoIsCopy)
                                    │ fails: retry later     │ damaged: deleted in the cloud, A sends again
item deleted, 24 h passed ───────────────────► deleted ──► B never fetches it
```

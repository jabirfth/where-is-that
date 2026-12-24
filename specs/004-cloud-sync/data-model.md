# Data Model: Cloud Sync

Stamps are hybrid-clock milliseconds, UTC (see [research.md](./research.md)). Schema version 3. The migration from version 2 is written test-first against the exported version 2 schema.

## Places (changed)

| Column | Change | Notes |
|---|---|---|
| `nameAt` | new, int | Stamp of the last name change. Version 2 rows get `updatedAt`. |
| `parentAt` | new, int | Stamp of the last parent change. Version 2 rows get `updatedAt`. |
| `deletedChangedAt` | new, int | Stamp of the last remove or undo. Version 2 rows get `deletedAt ?? updatedAt`. |
| `lastUsedAt` | unchanged | Merged by taking the larger value. |
| `deletedAt`, `updatedAt` | unchanged | `updatedAt` = the largest stamp of the row. |

## Items (changed)

| Column | Change | Notes |
|---|---|---|
| `photoId` | new, text, nullable | Fixed after creation. Version 2 rows get the file stem of `photoFile`. Synced. |
| `nameAt`, `placeAt` | new, int | As for places. Version 2 rows get `updatedAt`. |
| `deletedChangedAt` | new, int | As for places. |
| `purged` | new, bool, default false | True once a delete is final (photo removed, values cleared). Replaces "`photoFile` is null" as the test in `undoDelete` and `cleanUp`. |
| `photoFile` | unchanged, nullable | Null for an item synced from another phone, which shows a placeholder. |

Version 2 rows with `deletedAt` set and no `photoFile` become `purged = true`.

## LocalSettings (new, device only, never synced)

A key/value table (`key` text primary key, `value` text).

| Key | Value |
|---|---|
| `deviceId` | UUID, created once per install |
| `account` | email of the connected Google account; absent when not connected |
| `lastAccount` | the last account connected, kept after disconnecting, so that reconnecting the same account resumes |
| `lastSyncAt` | stamp of the last successful sync |
| `problem` | code of the current problem (`offline`, `signInNeeded`, `driveFull`, `damagedFile`, `newerVersion`, `unknown`); absent when there is none |
| `offerDismissed` | `true` once the backup offer was answered |
| `uploadedHash` | SHA-256 of the last uploaded canonical JSON |
| `seen:<fileName>` | Drive `md5Checksum` of each remote file already merged |

When an account other than `lastAccount` is connected, `uploadedHash` and every `seen:` key are cleared, so the new account's folder is read and written from scratch (edge case: different account).

## Sync file (`state-<deviceId>.json.gz`)

gzip of canonical JSON (sorted keys; records sorted by `id`):

```json
{
  "format": 1,
  "device": "<deviceId>",
  "writtenAt": 1767000000000,
  "places": [
    {"id": "…", "name": "Box 3", "nameAt": 1, "parent": "…", "parentAt": 2,
     "deleted": false, "deletedAt": 3, "lastUsedAt": 4}
  ],
  "items": [
    {"id": "…", "createdAt": 1, "photo": "…", "name": "Drill", "nameAt": 2,
     "place": "…", "placeAt": 3, "deleted": false, "deletedAt": 4}
  ],
  "settings": []
}
```

- `deletedAt` in the file is the stamp of the deletion flag (`deletedChangedAt`).
- A **purged** record is written with `id`, `deleted: true`, `deletedAt` and no other details. In a merge it contributes only its deletion flag, so a later edit on another phone brings the item back with that phone's details. A merged deleted item keeps the details of the copies that still had them; each phone drops them when it purges the item at start-up.
- `settings` holds `{key, value, at}` entries. It is empty for now: there is no shared setting yet.
- A file whose `format` is above what this version supports is not merged. The problem `newerVersion` is shown and the file is never overwritten, because each device writes only its own file.

## Merge rules (per record id)

1. For each detail, keep the value with the higher stamp. On equal stamps, keep the greater value in a fixed comparison, with null lowest.
2. `deleted` is merged in the same way. The record is shown as deleted only if the deletion stamp is greater than every detail stamp. Otherwise it is live, with its merged details.
3. `createdAt` takes the smaller value, `photo` takes any value that is not null, and `lastUsedAt` takes the larger value.
4. Repairs are then applied, in this order:
   - Break parent cycles: the place with the highest `parentAt` in the cycle goes to the top level.
   - A place whose parent is deleted or missing moves to the nearest live ancestor, or to the top level.
   - An item whose place is deleted or missing moves to the nearest live ancestor of that place, or to "No place".
   - A repair is a change every phone makes the same way: the repaired detail gets a stamp one past the larger of its own stamp and the removal stamps passed on the way up (for a loop, one past its own), so it wins over the state it repairs.
5. The merged result replaces the local rows in a single transaction. The local clock moves past the highest stamp seen.

Properties checked by randomised tests: the result of one merge is the same in any order of its inputs, and merging it again with itself or any of its inputs changes nothing; phones that keep syncing in random orders end with the same state; no item or place is lost, no live item or place hangs under a removed or unknown place, and live places form no loop.

## Sync status (in memory, derived)

`notConnected` · `connected(account, lastSyncAt)` · `syncing` · `problem(code)`. It is shown in Settings, and a problem also appears as a small non-blocking notice on the home screen.

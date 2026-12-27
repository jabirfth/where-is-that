# Feature Specification: Photo Sync

**Feature Branch**: `005-photo-sync`

**Created**: 2026-12-26

**Status**: Approved by the user, 2026-12-26. Amendment of 2026-12-27 (FR-001 sent at once, FR-003 exception, FR-022, User Story 3 scenarios 4 to 6) approved by the user, 2026-12-27.

**Input**: User description: "Increment 4: optional photo sync, compressed. Builds on increment 3 (cloud sync of non-photo data to the owner's Google Drive hidden app folder). The owner can switch photo sync on or off in Settings; it is off by default and switching it on states how much space it will use in Drive. Off: no photo is ever uploaded (only the non-photo data, as in increment 3). On: each photo is compressed on the device during sync (resized and re-encoded) before upload, then uploaded to the same hidden app folder; on another phone signed in to the same account, the compressed photo is downloaded and replaces the placeholder. The phone that took a photo keeps it at captured quality; local photos and gallery originals are never changed. Uploads are resumable or retried, run in small groups, and skip photos already in the cloud; photo uploads never delay the sync of non-photo data. Deleting an item eventually removes its photo from the cloud too. Reinstalling with photo sync on brings back the compressed photos. Settings shows photo sync progress (photos left to send), the space used, and a choice to send photos only on Wi-Fi (default on). Errors (no network, Drive full, interrupted upload, damaged photo file) never lose local data or photos. Done when: with photo sync off no photo is uploaded; with it on compressed photos appear on a second phone; local photos are unchanged. The owner confirmed on 2026-12-25 that removing the app's access in the Google account keeps the Drive copy: after a reinstall and new sign-in, items came back."

## Clarifications

### Session 2026-12-26

- Q: If photo backup is off on a phone, does it still download photos another phone uploaded? → A: Photo backup is one choice for the whole account, shared by every phone: on, every phone uploads and downloads; off, none does. "Wi-Fi only" stays a choice of each phone, since it is about that phone's data plan.
- Q: When are photos downloaded? → A: All automatically, in the background, on Wi-Fi by default.
- Q: Does switching photo backup off delete the photos already in Drive? → A: No, they are kept; switching it on again sends nothing twice.
- Q (during planning): Must photos be sent while the app is closed (SC-005)? → A: No. The 15 minutes count while the app is open, possibly over several sessions; a background job is left for later.

### Session 2026-12-27 (after the owner's phone checks)

- Q: Photo backup was switched off, then the app was uninstalled less than a minute later: after the reinstall, photo backup came back on. Why? → A: The choice waited 60 s of quiet before it was sent, and Android froze the app once it was left, so Drive still said "on". The choice is now sent at once, and any pending change is sent when the app leaves the screen.
- Q: After a reinstall with photo backup off, should the photos already in Drive come back? → A: The app asks once: "Drive holds N photos from earlier. Download them?" Yes fetches them; photo backup stays off and nothing is uploaded.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Choose to back up my photos (Priority: P1)

The owner already backs up their items to Google Drive. In Settings they find a separate photo backup choice, off by default, which applies to every phone on the account. Before they switch it on, the app tells them roughly how much Drive space their photos will use and that photos are only sent over Wi-Fi unless they change it. Once on, their photos are compressed on the phone and sent in the background; the photos on the phone stay exactly as they were.

**Why this priority**: the constitution makes photo sync a separate choice, off by default, and every other story depends on photos being in the cloud.

**Independent Test**: with cloud backup connected and 20 items, check that no photo has reached the Drive folder; switch photo backup on, accept, wait on Wi-Fi, and check that Drive holds 20 compressed photos, each smaller than its original, while the photos on the phone are byte-for-byte unchanged.

**Acceptance Scenarios**:

1. **Given** cloud backup is connected and photo backup has never been switched on, **When** any number of syncs run, **Then** no photo is uploaded, only the non-photo data of increment 3.
2. **Given** the owner switches photo backup on, **When** the confirmation is shown, **Then** it states the estimated Drive space for the current photos, that photos are compressed before upload, that the choice applies to every phone on the account, and that photos are sent on Wi-Fi only by default; nothing is sent until the owner confirms.
7. **Given** the owner switched photo backup on from phone A, **When** phone B syncs, **Then** phone B shows photo backup as on and starts uploading its own photos and fetching the others, with no action on phone B.
3. **Given** photo backup is on, **When** sync runs on Wi-Fi, **Then** every photo not yet in the cloud is compressed on the phone and uploaded, a few at a time, and the photos on the phone and in the gallery are unchanged.
4. **Given** photo backup is on and the phone is on mobile data with "Wi-Fi only" set, **When** sync runs, **Then** non-photo data syncs as usual, no photo is sent, and Settings says photos are waiting for Wi-Fi.
5. **Given** cloud backup is not connected, **When** the owner opens Settings, **Then** photo backup cannot be switched on and Settings says cloud backup must be connected first.
6. **Given** a new item is recorded while photo backup is on, **When** the next sync runs on an allowed network, **Then** its photo is uploaded without any action from the owner.

---

### User Story 2 - See my photos on my other phone (Priority: P1)

The owner uses a second phone with the same Google account. Items recorded on the first phone, which showed a placeholder there in increment 3, now show their photo once it has been backed up and fetched.

**Why this priority**: it is the "done when" condition of the increment and the main value photo backup brings.

**Independent Test**: with photo backup on for phone A, record 10 items on A; on phone B, signed in to the same account, check that after both sync on Wi-Fi the 10 items show their photo instead of the placeholder, at a quality where the object is easily recognisable.

**Acceptance Scenarios**:

1. **Given** phone A has uploaded the photo of an item, **When** phone B syncs on an allowed network, **Then** phone B fetches the photo and shows it in lists and on the item screen in place of the placeholder.
2. **Given** a photo is not yet fetched on phone B, **When** the owner looks at the item, **Then** the placeholder is shown and the item is fully usable, as in increment 3.
3. **Given** phone B fetched a compressed photo, **When** the owner opens the item, **Then** the photo is shown full screen at the compressed quality, and phone A still keeps its photo at captured quality.
4. **Given** phone B fetched a photo, **When** phone B goes offline, **Then** the photo stays visible: fetched photos are kept on the phone.

---

### User Story 3 - Get my photos back after a reinstall (Priority: P2)

The owner's phone is reset or the app is reinstalled. They connect the same Google account, and with the restored items come the compressed photos that were backed up.

**Why this priority**: photos are the slowest part of a catalogue to recreate; without this, a reinstall still loses every photo.

**Independent Test**: with 50 items whose photos are backed up, uninstall and reinstall, connect the same account, and check that all 50 items show their photo after sync on Wi-Fi.

**Acceptance Scenarios**:

1. **Given** backed-up photos and a reinstalled app, **When** the owner connects the same account, **Then** the items are restored first, as in increment 3, and their photos follow without blocking the use of the app.
2. **Given** photos are being fetched after a reinstall, **When** the owner searches, moves or renames items, **Then** those actions work immediately; items whose photo has not arrived show the placeholder.
3. **Given** the restored photos are compressed copies, **When** photo backup is on for this phone, **Then** they are not uploaded again.
4. **Given** photo backup is off for the account and Drive still holds photos of restored items that this phone lacks, **When** the first sync after connecting ends, **Then** the app asks once, stating how many photos and roughly how much data, whether to download them; photo backup is still shown as off.
5. **Given** that offer, **When** the owner accepts, **Then** those photos are fetched in the background (on Wi-Fi only if this phone's Wi-Fi only choice is on), no photo is uploaded, photo backup stays off on every phone, and no photo is removed from Drive.
6. **Given** that offer, **When** the owner declines, **Then** the items keep the placeholder, the offer is not shown again on this phone, and switching photo backup on later fetches the photos as in scenario 1.

---

### User Story 4 - Know where my photo backup stands (Priority: P2)

In Settings the owner sees whether photo backup is on, how many photos are left to send, how much Drive space the photos use, and whether sending waits for Wi-Fi. They can switch Wi-Fi only on or off and switch photo backup off.

**Why this priority**: photos are large; the owner must be able to tell when the backup is complete and control mobile data use.

**Independent Test**: with 30 photos waiting, open Settings and check that it shows 30 left, then shows the count going down during sync and "All photos backed up" at the end, with the space used.

**Acceptance Scenarios**:

1. **Given** photo backup is on, **When** the owner opens Settings, **Then** it shows the number of photos left to send (or "All photos backed up"), the space the photos use in Drive, and the Wi-Fi only choice.
2. **Given** "Wi-Fi only" is on, **When** the owner switches it off, **Then** waiting photos are sent on mobile data at the next sync.
3. **Given** photo backup is on, **When** the owner switches it off, **Then** the app states, before it takes effect, that the choice applies to every phone and that the photos already in Drive are kept; after that, no phone uploads or fetches photos, and photos already fetched stay on each phone.
5. **Given** photo backup was switched off and then on again, **When** sync runs, **Then** photos already in Drive are not uploaded again.
4. **Given** photos are being sent, **When** the owner keeps using the app, **Then** no screen waits for the upload.

---

### User Story 5 - Deleted items do not keep their photo in the cloud (Priority: P3)

When the owner deletes an item and the deletion becomes final, its photo is removed from Drive as well, so the cloud does not fill with photos of things that no longer exist.

**Why this priority**: it keeps Drive usage honest and removes photos the owner no longer wants kept, but nothing is lost if it happens later.

**Independent Test**: delete an item whose photo is backed up, let the undo window pass, sync, and check that its photo is gone from Drive and the reported space has gone down.

**Acceptance Scenarios**:

1. **Given** an item whose photo is in the cloud, **When** it is deleted and the deletion becomes final, **Then** the photo is removed from the cloud at a later sync.
2. **Given** an item deleted and then restored with undo, **When** sync runs, **Then** its photo stays in the cloud.
3. **Given** an item was deleted on phone A, **When** phone B syncs, **Then** phone B never fetches its photo again.

---

### User Story 6 - Problems never cost a photo (Priority: P1)

Networks drop, uploads stop half way, Drive fills up, and a photo file in the cloud may be damaged. None of this removes or changes a photo or an item on the phone, and the backup resumes by itself when the problem is gone.

**Why this priority**: with no server there is nothing to recover from; the constitution requires that sync never puts local data at risk.

**Independent Test**: with automated faults injected (lost connection mid-upload, Drive full, damaged photo in the cloud), check that every local photo and item is unchanged, that the right message is shown, and that the backup completes once the fault is removed.

**Acceptance Scenarios**:

1. **Given** an upload stops half way, **When** the next sync runs, **Then** the photo is sent again or resumed, and the cloud never keeps a partial photo as complete.
2. **Given** Drive is full, **When** a photo cannot be uploaded, **Then** non-photo data still syncs if it fits, Settings says Drive is full, and the photos wait.
3. **Given** a photo in the cloud is damaged, **When** another phone fetches it, **Then** it is not shown or stored as the item's photo, the placeholder stays, and the phone that took the photo uploads it again when it can.
4. **Given** any photo sync failure, **When** the owner looks at their items, **Then** every local photo and item is unchanged.
5. **Given** photo uploads are slow or failing, **When** the owner edits items, **Then** those edits reach the cloud on the same schedule as in increment 3.

---

### Edge Cases

- A photo is in the cloud but no phone has its item any more (deleted everywhere): it is removed at a later sync, never shown.
- An item's photo exists on no phone at captured quality (the phone that took it was reset before backing it up): the item keeps the placeholder everywhere.
- Two phones both have photo backup on and both hold the same photo (one original, one fetched copy): it is stored once in the cloud and never uploaded twice.
- Phone storage is almost full: fetching stops before the phone runs out of space and Settings says so; local data is never deleted to make room.
- The owner disconnects cloud backup while photos are uploading: uploads stop at once; photos already in Drive are kept, like the rest of the cloud copy.
- Removing the app's access in the Google account keeps the Drive copy, including photos (confirmed by the owner on 2026-12-25 for non-photo data); after a new sign-in, photo backup resumes.
- A very large photo (for example 50 MB from a high-resolution camera) is compressed to the same bounded size as any other photo.
- The owner switches photo backup off and on again: photos already in the cloud are not uploaded again.
- Two phones change the photo backup choice while offline: the later change wins on both, like any other shared setting.
- The owner switches photo backup off and uninstalls the app at once: the choice already reached Drive, so after a reinstall photo backup is still off, and the one-time download offer appears.
- An older app version (increment 3) on another phone ignores the photos in the cloud and keeps working.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Photo backup MUST be a separate choice from cloud backup, off by default, and available only while cloud backup is connected. It MUST be one choice for the whole account, shared by every phone: switching it on or off on one phone applies to all phones at their next sync, and when two phones change it, the later change wins. The change MUST be sent to the cloud at once, without the quiet time of other changes, and any change still waiting MUST be sent when the app leaves the screen.
- **FR-002**: Before photo backup is switched on, the app MUST show the estimated Drive space for the current photos, state that photos are compressed before upload, state that the choice applies to every phone on the account, and state the Wi-Fi only default; nothing MUST be sent before the owner confirms.
- **FR-003**: While photo backup is off, no phone MUST upload or fetch any photo, except the one-time download the owner accepts under FR-022.
- **FR-004**: Every photo MUST be compressed on the phone during sync before upload, to a bounded size (see Assumptions); there MUST be no path that uploads a photo uncompressed.
- **FR-005**: The phone that took a photo MUST keep it at captured quality; photo sync MUST NOT change, move or delete any local photo or gallery original.
- **FR-006**: A photo already in the cloud MUST NOT be uploaded again, whichever phone holds it.
- **FR-007**: Photo uploads MUST run in small groups, in the background, and MUST NOT delay the sync of non-photo data.
- **FR-008**: An interrupted upload MUST be retried or resumed at a later sync, and the cloud MUST NOT present a partial photo as complete.
- **FR-009**: A phone connected to the account MUST fetch the compressed photo of each live item whose photo it lacks, show it in place of the placeholder, and keep it for offline use. This applies while photo backup is on (FR-001).
- **FR-010**: Photos MUST be fetched automatically in the background, all of them, without the owner opening each item, so that they are available offline.
- **FR-011**: A fetched photo MUST be checked for damage before it is stored or shown; a damaged photo MUST be discarded and the placeholder kept.
- **FR-012**: When "Wi-Fi only" is on, photos MUST NOT be uploaded or fetched over mobile data; non-photo data MUST still sync on any network. "Wi-Fi only" MUST be on by default and MUST be a choice of each phone, not shared.
- **FR-013**: Settings MUST show whether photo backup is on, the number of photos left to send (or that all are backed up), the Drive space used by photos, whether photos are waiting for Wi-Fi, and the current photo problem if any.
- **FR-014**: Switching photo backup off MUST state its consequence before it takes effect and MUST stop all photo uploads. Photos already in the cloud MUST be kept, and photos already fetched MUST stay on each phone; switching photo backup on again MUST NOT upload them again.
- **FR-015**: When an item's deletion becomes final, its photo MUST be removed from the cloud at a later sync, and no phone MUST fetch it again. An item restored with undo MUST keep its photo in the cloud.
- **FR-016**: After a reinstall and connection to the same account, items MUST be restored first, as in increment 3, and their photos MUST follow without blocking use of the app; restored compressed photos MUST NOT be uploaded again.
- **FR-017**: No photo sync error (no network, expired sign-in, Drive full, interrupted transfer, damaged file, phone storage full) MUST change or remove any local item or photo; the backup MUST resume by itself once the cause is gone.
- **FR-018**: Fetching MUST stop before the phone's free storage runs out, and Settings MUST say so; local data MUST never be deleted to make room.
- **FR-019**: Disconnecting cloud backup MUST stop photo uploads and fetches at once; photos already in the cloud MUST be kept with the rest of the cloud copy.
- **FR-020**: Phones running the increment 3 version MUST keep syncing non-photo data correctly while photos are in the cloud.
- **FR-021**: All new text MUST be in the translation files, and the new Settings parts MUST support light and dark themes, screen readers and the largest text size.
- **FR-022**: When photo backup is off and the cloud holds photos of this phone's items that the phone lacks, the app MUST offer once per phone, after a sync, to download them, stating how many and the estimated size. Accepting MUST fetch them in the background under this phone's Wi-Fi only choice, without uploading or removing any photo and without changing photo backup. Declining MUST leave everything as it is, and the offer MUST NOT be shown again on this phone.

### Key Entities

- **Photo backup setting**: whether photo backup is on, shared by every phone on the account, with the time of its last change; and, for each phone, whether photos wait for Wi-Fi.
- **Cloud photo**: the compressed copy of one item's photo in the hidden app folder, identified by the photo's identity, which is fixed when the photo is taken and already synced with the item in increment 3. It has a size and a way to detect damage.
- **Local photo**: the photo file on a phone, either the captured original (on the phone that took it) or a fetched compressed copy. The app knows which of the two it is.
- **Photo queue**: per phone, the photos waiting to be sent and the photos waiting to be fetched, with what each is waiting for (network, Wi-Fi, space, retry).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With photo backup off, automated tests show that no photo ever reaches the cloud over any number of syncs.
- **SC-002**: With photo backup on, every uploaded photo is a compressed copy: for typical phone photos the cloud copy is at most one fifth of the original's size, and no uploaded photo exceeds the bounded size.
- **SC-003**: On the phone that took them, photos are byte-for-byte identical before and after photo sync.
- **SC-004**: With both phones on Wi-Fi and the apps open, a photo recorded on phone A appears on phone B within 2 minutes.
- **SC-005**: 200 photos are backed up on a typical home Wi-Fi connection within 15 minutes of the app being open, possibly over several sessions, and the app stays responsive during it.
- **SC-006**: While photos are uploading, an edit to an item reaches the other phone as quickly as without photo backup.
- **SC-007**: In automated fault tests (interrupted transfer, Drive full, damaged photo, no network, storage full), no local photo or item is changed or lost, and the backup completes after the fault is removed.
- **SC-008**: After a reinstall, the items are usable as fast as in increment 3, and all backed-up photos are back after sync on Wi-Fi.
- **SC-009**: Switching photo backup on takes at most 2 taps from Settings, including the confirmation.
- **SC-010**: The tap counts of increments 1 to 3 are unchanged.

## Assumptions

- Compressed photos are resized so that their longest side is at most 1,600 pixels and re-encoded at a quality where the object stays easily recognisable on a phone screen; the exact format and quality are a plan decision.
- Photo sync runs while the app is open or recently used, on the same schedule as increment 3, plus as long as the system allows after the app goes to the background; a photo backup that finishes only over several app sessions is acceptable.
- A phone that fetched a compressed copy treats it as its photo of the item; if the original is lost everywhere, the compressed copy is the best one left, and it is never uploaded again in its place.
- The space estimate before switching on is based on the number of photos and the typical compressed size; it does not need to be exact.
- Photos stay in the same hidden app folder as the rest of the cloud copy, so the app still sees no other Drive file, and removing the app from Google Drive's app list deletes them along with the rest.
- Encryption of photos is not part of this increment (increment 5).
- iOS and iCloud are not part of this increment (increment 7); on iOS the photo backup choice is not offered.
- Each item has exactly one photo that never changes once taken (as in increments 1 to 3).

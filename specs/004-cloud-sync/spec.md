# Feature Specification: Cloud Sync

**Feature Branch**: `004-cloud-sync`

**Created**: 2026-12-24

**Status**: Approved by the user, 2026-12-24

**Input**: User description: "Increment 3: cloud sync of all non-photo data to the owner's own Google Drive, compressed. Items, places and shared settings are copied to the owner's Google Drive (hidden app folder, the app cannot see other Drive files) so that reinstalling the app restores all non-photo data and two Android phones signed in to the same Google account converge after offline edits (latest change to a record wins, deletions included). The app stays local-first: it works fully offline, no account screen at first launch, cloud connection is offered after the first item and is opt-in (nothing leaves the phone without consent). Every file uploaded is compressed on the device before upload; no uncompressed upload path exists. Uploads are grouped and skipped when nothing changed. Photos are not uploaded in this increment: other devices show a placeholder, and Settings says so plainly. Settings shows connection state, last sync, a way to sync now, and to disconnect; it warns that disconnecting the app from Google Drive deletes the cloud copy. Sync errors (no network, expired sign-in, corrupt or interrupted files) never lose local data. Done when: every uploaded file is compressed; reinstalling restores all non-photo data; two phones converge after offline edits."

## Clarifications

### Session 2026-12-24

- Q: When both phones change the same record offline, does "latest change wins" apply to the whole record or to each detail? → A: To each detail: a rename on one phone and a move on the other both survive.
- Q: Does disconnecting in the app delete the cloud copy? → A: No, it is kept, so reconnecting later resumes from it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Connect my Google Drive (Priority: P1)

After recording their first item, the owner sees a short, dismissible offer to keep a copy in their own Google Drive. They accept, choose their Google account, and from then on their items and places are copied to a hidden app folder in that Drive. Nothing is sent before they accept, and the app never asks for an account at first launch.

**Why this priority**: every other story depends on a connected account, and the constitution requires consent before anything leaves the phone.

**Independent Test**: on a fresh install, record an item without any account question; accept the offer, connect, and check that Settings shows "Connected" with the account and a last sync time, and that the Drive's hidden app folder now holds the app's files.

**Acceptance Scenarios**:

1. **Given** a fresh install, **When** the app opens for the first time, **Then** the home screen is shown with no account or cloud question.
2. **Given** the owner has just recorded their first item, **When** the item is saved, **Then** a dismissible offer to back up to Google Drive is shown once, without blocking the screen.
3. **Given** the offer is shown, **When** the owner dismisses it, **Then** it is not shown again, nothing is sent, and connecting remains available in Settings.
4. **Given** the owner taps connect (from the offer or Settings), **When** they choose a Google account and allow access, **Then** the app states that it can see only its own hidden folder, the first sync starts, and Settings shows the account, "Connected" and the last sync time.
5. **Given** the owner cancels the Google account choice or refuses access, **When** they return to the app, **Then** nothing is sent, the app works as before, and Settings shows "Not connected".
6. **Given** the app is not connected, **When** the owner uses any feature of increments 1 and 2, **Then** no data is sent anywhere.

---

### User Story 2 - Get everything back after a reinstall (Priority: P1)

The owner's phone is reset, or they uninstall and reinstall the app. They connect the same Google account, and all their items, places and nesting come back. Photos stay on the old phone in this increment, so restored items show a placeholder instead.

**Why this priority**: losing a catalogue of hundreds of items is the main risk the cloud copy exists to remove.

**Independent Test**: with 50 items in nested places synced, uninstall the app, reinstall it, connect the same account, and check that every item's name, place path and dates are back, and that each shows a photo placeholder.

**Acceptance Scenarios**:

1. **Given** a synced catalogue and a reinstalled app, **When** the owner connects the same Google account, **Then** every item, place and nesting relation is restored within 30 seconds for 1,000 items on a normal connection.
2. **Given** restored items whose photo is not on this phone, **When** they appear in lists or on the item screen, **Then** a placeholder is shown in place of the photo, and the item is fully usable (search, move, rename, delete).
3. **Given** the owner recorded new items on the fresh install before connecting, **When** they connect, **Then** those items are kept and merged with the restored ones; nothing is lost on either side.
4. **Given** items deleted before the reinstall, **When** the catalogue is restored, **Then** they do not come back.

---

### User Story 3 - Two phones stay in step (Priority: P1)

The owner uses two Android phones with the same Google account. They edit on either one, even offline, and once both have synced they show the same items and places.

**Why this priority**: it is the "done when" condition of the increment and proves that offline edits are never lost or duplicated.

**Independent Test**: connect two phones; put both in airplane mode; on phone A add an item and rename a place, on phone B move an item and delete another; turn the network back on, sync both, and check that both show identical data.

**Acceptance Scenarios**:

1. **Given** two connected phones, **When** an item is added, renamed, moved or deleted on one and both sync, **Then** the other phone shows the same change.
2. **Given** a place is created, renamed, moved or removed on one phone, **When** both sync, **Then** the other phone shows the same places, nesting and item paths.
3. **Given** both phones edited different records while offline, **When** both sync, **Then** all edits from both phones are present on both.
4. **Given** both phones changed the same record while offline, **When** both sync, **Then** both phones end with the same result, decided detail by detail as stated in FR-008; for example, if phone A renamed an item and phone B moved it, both phones show the new name in the new place.
5. **Given** an item was deleted on one phone and changed on the other while offline, **When** both sync, **Then** both phones end with the same result, following the same rule (a deletion wins unless a detail was changed after it).
6. **Given** a place was removed on one phone while the other phone put an item in it offline, **When** both sync, **Then** the item is not lost: it ends in the place that contained the removed one, or with "No place".
7. **Given** an item recorded on phone A, **When** phone B shows it, **Then** it has a photo placeholder, and Settings on phone B explains that photos stay on the phone that took them.

---

### User Story 4 - See and control sync in Settings (Priority: P2)

The owner opens Settings from the home screen. It shows whether the app is connected and to which account, when the last sync succeeded, any problem in plain words, a button to sync now, a button to disconnect, and a plain statement that photos are not copied to the cloud yet.

**Why this priority**: the owner needs to trust that the copy is up to date and be able to stop it.

**Independent Test**: open Settings while connected, tap sync now and check the last sync time updates; disconnect and check that changes are no longer sent; reconnect and check that changes made meanwhile are sent.

**Acceptance Scenarios**:

1. **Given** the home screen, **When** the owner opens Settings, **Then** it shows the connection state, the account, the time of the last successful sync and, when relevant, the current problem.
2. **Given** the app is connected, **When** the owner taps sync now, **Then** a sync runs, its progress is visible, and the last sync time updates when it succeeds.
3. **Given** Settings, **When** the owner reads the cloud section, **Then** it states that photos stay on this phone and are not copied in this version.
4. **Given** Settings, **When** the owner reads the cloud section, **Then** it states that removing the app from Google Drive's app list deletes the cloud copy, while the data on the phone stays.
5. **Given** the app is connected, **When** the owner taps disconnect, **Then** the consequence is stated in plain words before it takes effect, and afterwards nothing more is sent; the cloud copy is kept, so reconnecting later resumes from it.
6. **Given** the app was disconnected, **When** the owner connects again with the same account, **Then** changes made while disconnected are merged and sent.

---

### User Story 5 - Sync works without thinking about it (Priority: P2)

The owner never needs to remember to sync. Changes are sent shortly after they are made, and the cloud's changes are fetched when the app opens. Bad network, an expired sign-in or a damaged cloud file never damage the data on the phone.

**Why this priority**: a backup that depends on a manual step is soon out of date.

**Independent Test**: make 20 edits in a minute and check that they reach the cloud in a small number of grouped uploads; make no edit and check that nothing is uploaded; cut the network mid-sync and check that local data is unchanged and the next sync completes.

**Acceptance Scenarios**:

1. **Given** the app is connected, **When** the owner makes changes, **Then** they are sent automatically within 5 minutes while the app is open and a network is available, grouped rather than one upload per change.
2. **Given** the app is connected, **When** the app is opened, **Then** changes from the cloud are fetched without blocking the screen.
3. **Given** nothing changed since the last sync, **When** a sync runs, **Then** nothing is uploaded.
4. **Given** there is no network, **When** a sync is due, **Then** it waits for the network, the app works as normal, and no error message interrupts the owner.
5. **Given** the network drops during a sync, **When** the network returns, **Then** the next sync completes, and neither the phone nor the cloud copy is left half-updated.
6. **Given** the Google sign-in has expired or access was removed, **When** a sync is attempted, **Then** local data is untouched, Settings shows the problem and a way to sign in again, and a small non-blocking notice says sync is paused.
7. **Given** a cloud file is damaged or unreadable, **When** a sync reads it, **Then** it is skipped, local data is untouched, and Settings reports the problem.

### Edge Cases

- The Google Drive is full: the upload fails, local data is untouched, and Settings says the Drive is full.
- The owner connects a different Google account than before: the two accounts' copies are never mixed; the phone's data is merged with the new account's copy only.
- The phone clock is wrong by hours or days: changes are still never lost or duplicated, though the order of conflicting changes may follow the wrong clock.
- An item is deleted and the deletion undone within 5 seconds: the item is not deleted on other phones.
- A sync is running when the owner makes a change: the change is included in the next sync and not lost.
- The app is closed or killed during a sync: no local data is lost, and the next sync completes.
- A second phone has never synced and holds its own items: connecting merges them; nothing is replaced.
- An item's place exists on one phone only, because it arrived in a later sync: the item shows its place as soon as both have arrived, and is never shown with a wrong place.
- The cloud holds data written by a newer version of the app: this version does not damage it, and Settings asks the owner to update the app.
- Very large catalogue (5,000 items): sync still completes and the app stays responsive while it runs.
- The text size is at its largest and a screen reader is on: the Settings cloud section and the connection offer are fully usable.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The app MUST NOT send any data, or ask for an account, before the owner explicitly connects a Google account. First launch MUST have no account step.
- **FR-002**: After the first item is recorded, the app MUST offer once, without blocking, to back up to the owner's Google Drive. Connecting MUST also be available at any time in Settings.
- **FR-003**: When connected, the app MUST store its data only in a hidden app folder of the owner's Google Drive, and MUST have access to no other Drive file. The connection screen MUST say so.
- **FR-004**: Synced data MUST include every item (name, place, dates), every place (name, container, last use), every deletion, and every setting shared between devices. Device-only state (the place used for new items, the connection itself, the dismissed offer) MUST NOT be synced.
- **FR-005**: Photos MUST NOT be uploaded in this increment. An item whose photo is not on the phone MUST show a placeholder and remain fully usable.
- **FR-006**: Every file the app uploads MUST be compressed on the phone before it leaves the phone. There MUST be no way for any part of the app to upload uncompressed data.
- **FR-007**: Changes MUST be uploaded in groups, at most once every few minutes while edits continue, and nothing MUST be uploaded when nothing changed since the last successful sync.
- **FR-008**: When the same record was changed on two phones, conflicts MUST be decided detail by detail (for an item: name, place; for a place: name, container): for each detail, the change made last wins, and changes to different details all survive. A deletion MUST count as a change of the whole record: the record stays deleted unless a detail was changed after the deletion, in which case it stays with all its latest details.
- **FR-009**: After every phone has synced with no new edits, all phones connected to the same account MUST show identical items, places, nesting and deletions, whatever the order in which they synced.
- **FR-010**: Each phone MUST never overwrite another phone's uploaded data; a sync MUST NOT require two phones to be online at the same time.
- **FR-011**: Connecting a phone that already holds data to an account that already holds data MUST merge the two; nothing on either side is replaced or lost.
- **FR-012**: An item MUST NOT be lost because its place was removed on another phone: it MUST move to the place that contained the removed one, or to "No place".
- **FR-013**: A deletion MUST be sent only after its undo time has passed; an undone deletion MUST NOT reach other phones.
- **FR-014**: Sync MUST run automatically when the app opens, after changes as described in FR-007, and when the owner taps sync now. It MUST never block the screen or delay any local action.
- **FR-015**: No sync failure (no network, interrupted transfer, expired or removed access, full Drive, damaged or unreadable file, data from a newer app version) MUST change or lose local data. A failed sync MUST leave the cloud copy as usable as it was before.
- **FR-016**: Settings MUST be reachable from the home screen and MUST show: connection state and account; time of the last successful sync; the current problem, if any, in plain words with the action to fix it; sync now; disconnect; a statement that photos are not copied in this version; and a warning that removing the app from Google Drive's app list deletes the cloud copy.
- **FR-017**: Disconnecting MUST state its consequence before it takes effect and MUST stop all uploads. Local data MUST stay. The cloud copy MUST be kept, so that reconnecting the same account resumes from it; removing it is done by removing the app from Google Drive's app list, as Settings explains.
- **FR-018**: All features of increments 1 and 2 MUST keep working offline and without an account, at the same speed as before.
- **FR-019**: All new text MUST be translatable, and all new screens and messages MUST follow the phone's theme and text size and work with a screen reader.
- **FR-020**: Data recorded before this update MUST be synced in full on first connection, with no change for the owner.

### Key Entities

- **Item**, **Place**: unchanged for the owner. Each also records when it last changed and whether it was deleted, so that changes and deletions can be shared between phones.
- **Shared setting**: a preference that should be the same on every phone of the owner. None exists yet; the sync carries them when they are added.
- **Device**: one installation of the app connected to an account. Each has its own identity and its own copy in the cloud folder, so that phones never overwrite each other.
- **Cloud copy**: the compressed data held in the hidden app folder of the owner's Google Drive. It belongs to one Google account.
- **Sync status**: per phone, whether it is connected, the account, the last successful sync and the current problem. It is not synced.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of files that reach the cloud are compressed, checked on every file in automated tests and by inspecting the Drive folder at the demo.
- **SC-002**: After a reinstall and connection to the same account, 100% of items, places, nesting relations and deletions are restored; 1,000 items restore within 30 seconds on a normal connection.
- **SC-003**: Two phones that edit offline in any order and then sync show identical data in 100% of automated randomised runs and at the two-phone demo.
- **SC-004**: When nothing changed, a sync uploads 0 bytes.
- **SC-005**: The compressed cloud copy of 1,000 items is at most one third of the size of the same data uncompressed.
- **SC-006**: Changes made while connected reach the cloud within 5 minutes while the app is open and a network is available.
- **SC-007**: In airplane mode, every acceptance scenario of increments 1 and 2 still succeeds, and no error message interrupts the owner.
- **SC-008**: No injected failure (network cut, app killed, expired access, damaged file, full Drive) changes or loses local data, in 100% of automated tests.
- **SC-009**: Connecting from the offer takes at most 4 taps, excluding the Google account screens.
- **SC-010**: Adding, finding and moving an item still meet the 3-tap, 1-tap-plus-typing and 3-tap budgets.

## Assumptions

- The cloud is Google Drive on Android only. iCloud and iOS sync come in increment 7.
- One owner and one Google account per phone. Sharing a catalogue between different accounts is not part of this increment.
- Data in the cloud copy is compressed but not encrypted; encryption is increment 5. Only the owner's Google account can read the hidden app folder.
- Photo sync is increment 4. Until then, a phone shows its own photos and placeholders for photos taken on other phones.
- Sync runs while the app is open (on opening, after edits, on request). Sync while the app is closed is not required in this increment.
- Non-photo data is small, so sync uses any available network, mobile data included; a Wi-Fi-only choice comes with photo sync.
- "Latest change" is judged by each phone's clock. Phones with a correct clock give the expected result; a wrong clock can only change which of two conflicting edits wins.
- Deleted records keep a deletion marker so other phones learn about the deletion, including phones that stay offline for months.
- The Google project and its sign-in setup already exist (see `docs/analysis/2026-12-24-google-cloud-setup.md`); while it is in testing mode, Google asks the owner to sign in again every 7 days, which appears as the expired sign-in case.
- Settings is a new screen reached from the home screen; it holds only the cloud section in this increment.
- Export/import between platforms is increment 6.

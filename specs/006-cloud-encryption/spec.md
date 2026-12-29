# Feature Specification: Cloud Encryption

**Feature Branch**: `006-cloud-encryption`

**Created**: 2026-12-29

**Status**: Approved by the user, 2026-12-29 (planning requested). SC-006 and the rewrite assumption adjusted during planning, see research.md. FR-011 and SC-003 narrowed after analysis on 2026-12-29: the sealed off marker, which holds no user data, stays in the cloud (data-model.md, "Off marker"). SC-001 and two Key Entities (Encryption setting, Rewrite progress) reworded the same day to match the plan: the envelopes are not encrypted, and the setting and progress are worked out at each sync.

**Input**: User description: "Increment 5: optional encryption of the cloud copy. Builds on increments 3 and 4 (compressed sync of items, places, shared settings and, optionally, photos to the hidden app folder of the owner's Google Drive). The owner can switch encryption on or off in Settings; it is off by default and available only while cloud backup is connected. When on, every file the app writes to the cloud (state files and photos) is compressed first, then encrypted on the phone, so that the cloud copy is unreadable without the key. The key is protected by a passphrase chosen by the owner and by a recovery code shown once; before activation the app states plainly that losing both the passphrase and the recovery code makes the cloud copy unrecoverable. Encryption is one choice for the whole account, like photo backup: switching it on or off on one phone rewrites the cloud files and the other phones ask for the passphrase (or recovery code) once before they can sync again. On a new phone or after a reinstall, the owner connects the same account, enters the passphrase or the recovery code, and gets the items and photos back. The owner can change the passphrase and get a new recovery code. Local data on the phone stays as it is (not encrypted by this increment). Errors (wrong passphrase, interrupted rewrite, a phone still on increment 4) never lose local data and never leave a mix the app cannot read. Done when: with encryption on, cloud files are unreadable without the key; the recovery code works on a new phone; switching off returns to plain compressed files."

## Clarifications

### Session 2026-12-29

- Q: How does the owner confirm the recovery code was saved? → A: They tick "I have saved it"; a Share button lets them send the code to a password manager or a note first.
- Q: What do the encrypted phones do about the plain file a phone on an older version keeps writing? → A: Nothing: no phone will run an older version. Encryption ships in the first published version (v0), installed on every phone; phones on development builds are updated before encryption is switched on.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Encrypt my cloud copy (Priority: P1)

The owner already backs up to Google Drive. In Settings they find an encryption choice, off by default. Before switching it on, they choose a passphrase and the app shows a recovery code once. The app says in plain words that the passphrase or the recovery code is needed on any new phone, and that losing both makes the cloud copy unrecoverable, while the data on this phone stays. Once confirmed, the phone rewrites every file it keeps in Drive, compressed then encrypted, and from then on writes only encrypted files.

**Why this priority**: it is the purpose of the increment: what sits in Drive is readable by no one without the key, including anyone who gets access to the Google account.

**Independent Test**: with cloud backup connected, 20 items and photo backup on, switch encryption on and complete the steps; then check that every file in the Drive folder is unreadable without the key (no item name, place name or image can be recovered from any file), and that the items and photos on the phone are unchanged.

**Acceptance Scenarios**:

1. **Given** cloud backup is not connected, **When** the owner opens Settings, **Then** encryption cannot be switched on and the app says cloud backup must be connected first.
2. **Given** cloud backup is connected, **When** the owner switches encryption on, **Then** the app asks for a passphrase twice, refuses one that is too weak and says why, and nothing changes in Drive until every step is complete.
3. **Given** a passphrase is accepted, **When** the recovery code is shown, **Then** the app states that the passphrase or this code is needed on a new phone or after a reinstall, that losing both makes the cloud copy unrecoverable, and that the code is not shown again; a Share button sends the code to another app, such as a password manager, and encryption is switched on only after the owner ticks "I have saved it".
4. **Given** the owner confirmed, **When** sync runs, **Then** every state file and every photo in Drive is replaced by an encrypted copy, compressed before encryption, and Settings shows the progress until it ends.
5. **Given** encryption is on, **When** the owner records, changes or deletes items, **Then** everything sent to Drive is encrypted, and syncing feels as before.
6. **Given** encryption is on, **When** the owner cancels at any step before the final confirmation, **Then** encryption stays off and Drive is unchanged.

---

### User Story 2 - My other phone joins with the passphrase (Priority: P1)

The owner has a second phone on the same account. After encryption is switched on, that phone cannot read the cloud copy until the owner enters the passphrase or the recovery code on it, once. It keeps working offline meanwhile, and its own changes are kept for later. Then it syncs as before, encrypted.

**Why this priority**: encryption is one choice for the account; without this, the second phone stops syncing for good.

**Independent Test**: with phones A and B in sync, switch encryption on from A; on B check that a notice asks for the passphrase, that items can still be recorded and found, and that after entering the passphrase B shows A's changes and A shows B's changes.

**Acceptance Scenarios**:

1. **Given** encryption was switched on from phone A, **When** phone B syncs, **Then** B shows encryption as on, says that the passphrase is needed to keep syncing, uploads nothing unencrypted, and keeps every local change.
2. **Given** B asks for the passphrase, **When** the owner enters the passphrase or the recovery code, **Then** B syncs: it gets A's changes and sends its own, encrypted; it does not ask again on later syncs.
3. **Given** B asks for the passphrase, **When** the owner enters a wrong one, **Then** the app says it is wrong, nothing changes, and the owner can try again.
4. **Given** B is waiting for the passphrase, **When** the owner records, moves, renames or searches items on B, **Then** everything works as before (Local-First).

---

### User Story 3 - Get everything back on a new phone (Priority: P1)

The owner's phone is lost, reset or the app is reinstalled. They connect the same Google account, enter the passphrase or the recovery code, and get their items, places and photos back.

**Why this priority**: a backup that cannot be restored is worthless; this proves the recovery code does its job.

**Independent Test**: with 50 items backed up and encrypted, install the app on a phone that never held them, connect the account, enter the recovery code, and check that all 50 items come back with their places, and their photos when photo backup is on.

**Acceptance Scenarios**:

1. **Given** an encrypted cloud copy, **When** the owner connects the account on a new phone, **Then** the app says the backup is encrypted and asks for the passphrase or the recovery code before restoring anything.
2. **Given** the owner enters the correct passphrase or recovery code, **When** sync runs, **Then** items and places come back first, then photos, as in increments 3 and 4.
3. **Given** the owner has neither, **When** they choose to give up on the cloud copy, **Then** the app states that the encrypted copy will be replaced and is lost for good, and only after confirmation starts a new, empty cloud copy from this phone, still encrypted with a new passphrase and recovery code.
4. **Given** the app asks for the passphrase, **When** the owner leaves the question unanswered, **Then** the app works offline with its local data and asks again later; nothing in Drive is changed.

---

### User Story 4 - Change the passphrase or get a new recovery code (Priority: P2)

From Settings, the owner can choose a new passphrase, or get a new recovery code when the old one may be lost or seen by someone else. Other phones keep syncing without asking again.

**Why this priority**: passphrases leak or get forgotten; without this the only way out is switching encryption off and on again.

**Independent Test**: with encryption on and two phones, change the passphrase on A, then check that the old passphrase no longer opens the backup on a new phone, that the new one does, and that B kept syncing without asking.

**Acceptance Scenarios**:

1. **Given** encryption is on, **When** the owner changes the passphrase, **Then** the app first asks for the current passphrase or the recovery code; after the change, only the new passphrase and the recovery code open the backup on a new phone.
2. **Given** encryption is on, **When** the owner asks for a new recovery code, **Then** the app asks for the current passphrase, shows the new code once with the same warnings as at activation, and the old code no longer works.
3. **Given** the passphrase or recovery code changed on phone A, **When** phone B syncs, **Then** B keeps syncing without asking for anything.

---

### User Story 5 - Switch encryption off (Priority: P2)

The owner can switch encryption off. The app states what happens first: the cloud copy becomes readable by anyone with access to the Google account. Then every file in Drive is rewritten as plain compressed files, as before this increment, and the other phones follow without asking.

**Why this priority**: the choice must be reversible, and it is the "done when" of switching back to plain compressed files.

**Independent Test**: with encryption on, two phones and photos backed up, switch it off on A, then check that every file in Drive is again a plain compressed file readable as in increment 4, and that B keeps syncing without entering anything.

**Acceptance Scenarios**:

1. **Given** encryption is on, **When** the owner switches it off, **Then** the app states, before it takes effect, that the cloud copy will no longer be protected and that this applies to every phone, and asks for the passphrase or recovery code.
2. **Given** the owner confirmed, **When** sync runs, **Then** every file in Drive is replaced by a plain compressed copy, Settings shows the progress, and once it ends no encrypted file is left.
3. **Given** encryption was switched off from A, **When** B syncs, **Then** B shows encryption as off and syncs plain files without asking for anything.

---

### User Story 6 - Problems never cost data (Priority: P1)

Rewriting every file in Drive takes time and can be cut by a lost network, a closed app or a full Drive. Whatever happens, local data is never lost, the cloud copy stays readable with the key, and the rewrite resumes where it stopped.

**Why this priority**: encryption touches every file of the backup at once; a fault in the middle must not cost the backup.

**Independent Test**: start switching encryption on with 50 photos, cut the network after 10, close the app, reopen it on Wi-Fi, and check that the rewrite completes, every item and photo is readable from a new phone with the passphrase, and nothing on the phone changed.

**Acceptance Scenarios**:

1. **Given** a rewrite is under way, **When** the network drops or the app is closed, **Then** the files already rewritten and the files not yet rewritten are both readable by the app with the key, and the rewrite resumes at the next sync.
2. **Given** a rewrite is under way, **When** a new phone connects, **Then** it can restore everything with the passphrase or recovery code, whatever the progress.
3. **Given** an encrypted file is damaged or was changed by someone else, **When** a phone reads it, **Then** the phone rejects it, says so in Settings, keeps its own data, and does not show or merge anything from that file.

---

### Edge Cases

- Encryption is switched on from two phones while both are offline: the later choice wins on both, like any shared setting; the phone whose choice lost asks for the passphrase of the winner, and its own passphrase is never used.
- The owner switches encryption off and on again: a new key is made, a new recovery code is shown, and every phone asks for the new passphrase once.
- The owner forgets the passphrase but has the recovery code: the recovery code opens the backup and lets them set a new passphrase.
- The owner disconnects cloud backup on a phone: the key is forgotten on that phone; connecting again asks for the passphrase.
- Connecting a different Google account: the key of the first account is never used for the second.
- Drive fills up during a rewrite: the rewrite stops, Settings says Drive is full, and the files already there stay readable.
- Photo backup is off: only the state files are rewritten; the photos kept in Drive from before are rewritten too, so that nothing readable stays.
- The phone is on mobile data with "Wi-Fi only" on: state files are rewritten at once; photos are rewritten only on Wi-Fi, and Settings says some photos are still unencrypted.
- A passphrase is typed with a different keyboard or case on another phone: it does not match; the app says the passphrase is wrong, and the recovery code still works.
- Someone with access to the Google account replaces an encrypted file with an old encrypted copy: the app does not let it undo newer changes (the merge keeps the latest change of each record, as before).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Encryption MUST be a separate choice from cloud backup and photo backup, off by default, and available only while cloud backup is connected. It MUST be one choice for the whole account, shared by every phone; when two phones change it, the later change wins.
- **FR-002**: Before encryption is switched on, the app MUST ask for a passphrase twice, refuse weak ones with the reason, show a recovery code once, and state that the passphrase or the recovery code is needed on a new phone, that losing both makes the cloud copy unrecoverable, and that the data on the phone is not affected. Nothing MUST change in the cloud before the owner completes every step.
- **FR-003**: While encryption is on, every file the app writes to the cloud (state files and photos) MUST be compressed, then encrypted on the phone. No file MUST be written unencrypted, including by a phone that does not hold the key.
- **FR-004**: Without the key, no item name, note, place name, setting or photo MUST be recoverable from any file in the cloud. Each encrypted file MUST be checked when read, and a damaged or altered file MUST be rejected without changing local data.
- **FR-005**: Switching encryption on or off MUST rewrite every file the app keeps in the cloud to the new form. The rewrite MUST resume after any interruption, and at every moment every file MUST stay readable by a phone that holds the key.
- **FR-006**: A phone that cannot read the cloud copy because it lacks the key MUST say so, ask for the passphrase or recovery code, keep working offline, keep its local changes, and send nothing until the key is entered. Once entered, the key MUST be kept on that phone, protected by the phone, and MUST NOT be asked again until the phone disconnects, the app is reinstalled, or encryption is switched off and on again.
- **FR-007**: A wrong passphrase or recovery code MUST be refused with a clear message and MUST change nothing.
- **FR-008**: On a new phone or after a reinstall, the app MUST ask for the passphrase or recovery code before restoring, then restore items and places first and photos next, as in increments 3 and 4.
- **FR-009**: An owner who has neither the passphrase nor the recovery code MUST be able to start a new cloud copy from the phone, after the app states that the old copy is lost for good and they confirm.
- **FR-010**: Changing the passphrase MUST require the current passphrase or the recovery code. Getting a new recovery code MUST require the current passphrase. After either change, the old passphrase or old code MUST no longer open the backup, and the other phones MUST keep syncing without asking.
- **FR-011**: Switching encryption off MUST state before it takes effect that the cloud copy will no longer be protected and that every phone is concerned, and MUST require the passphrase or recovery code. Once the rewrite ends, every state file and photo in the cloud MUST be a plain compressed file, readable as in increment 4; only a small marker without user data, which increment 4 ignores, may stay encrypted.
- **FR-012**: Settings MUST show whether encryption is on, whether this phone holds the key, and while a rewrite runs, how many files are left; it MUST say when some photos wait for Wi-Fi to be rewritten.
- **FR-013**: The passphrase and recovery code MUST never leave the phone, MUST never be written to the cloud, logs or the phone's storage in readable form, and the app MUST NOT offer to remind them.
- **FR-014**: Local data on the phone (database and photos) MUST stay as it is; this increment encrypts only the cloud copy.
- **FR-015**: Unchanged data MUST NOT be uploaded again because of encryption (Compact by Default), except during the one-time rewrite.
- **FR-016**: The recovery code screen MUST offer to share the code with another app, and encryption MUST be switched on only after the owner ticks that the code is saved.
- **FR-017**: All new text MUST be in the translation files, and the new screens MUST support light and dark themes, screen readers and the largest text size. Passphrase fields MUST allow showing the typed text on demand.

### Key Entities

- **Encryption setting**: whether encryption is on for the account, shared by every phone, with the time of its last change, and an identity for the current key so that a phone knows when its stored key is out of date. It is not stored as a value: every phone works it out at each sync from the key envelopes and off markers in the cloud, which every phone can list, even without the key.
- **Data key**: the secret that encrypts the cloud files. It is never stored in the cloud in readable form.
- **Key envelope**: kept in the cloud, it holds the data key locked by the passphrase and, separately, by the recovery code. Changing the passphrase or the recovery code replaces the envelope, not the data key.
- **Recovery code**: a long random code shown once, able to unlock the data key on its own.
- **Rewrite progress**: how many cloud files are still in the old form, counted by each phone at each sync for its Settings screen. It is not stored in the cloud: any phone holding the current key finds the files in the old form from the listing and rewrites them.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With encryption on, 100% of the state files and photos in the cloud folder are encrypted once the rewrite ends. Key envelopes stay readable but hold only locked keys. A search of every file, envelopes included, for 20 known item names, place names and notes finds none.
- **SC-002**: The recovery code alone restores 100% of items, places and photos on a phone that never held them.
- **SC-003**: After switching encryption off, 100% of the state files and photos in the cloud folder are plain compressed files that a phone on increment 4 reads.
- **SC-004**: Switching encryption on takes the owner under 2 minutes, from opening Settings to the start of the rewrite, recovery code included.
- **SC-005**: For 1,000 items without photos, the rewrite of the state files ends within 1 minute on Wi-Fi; photos are rewritten at the pace of increment 4 uploads.
- **SC-006**: Encrypted cloud files are at most 1% or 64 bytes larger, whichever is greater, than the same compressed files without encryption.
- **SC-007**: In fault tests (network cut, app closed, Drive full, damaged file, wrong passphrase) no local item, place or photo is lost, and no phone holding the key meets a file it cannot read.
- **SC-008**: Entering the passphrase on a second phone takes 1 step from the notice, and later syncs never ask again.
- **SC-009**: The tap budgets of increments 1 and 2 are unchanged.

## Assumptions

- The key is kept on each phone after the owner enters it once, protected by the phone's secure storage; the owner is not asked for it at each launch. Losing the phone does not expose the cloud copy beyond what the unlocked phone already shows.
- A passphrase is weak when it has fewer than 12 characters; the app does not impose character classes. The recovery code is long and random, grouped for easy copying, and can be pasted.
- Encryption protects the contents of the files, not their number, size or timing; file names stay random identifiers that reveal nothing about items.
- There is no limit on wrong attempts; each attempt takes about a second on purpose, so that guessing is slow.
- The rewrite can be done by any phone that holds the current key, so it finishes even if the phone where the owner switched is lost; each phone writes only its own state file.
- Every phone runs a version with encryption before it is switched on: encryption ships in the first published version (v0), and development builds are updated first. Phones on older versions are not handled.
- Increment 6 (export and import) and increment 7 (iCloud) will reuse the same encryption choice; they are out of scope here.
- Encrypting the data on the phone itself is out of scope; the phone's own lock protects it.

# Feature Specification: Export and Import, Accessibility, Android Release

**Feature Branch**: `007-export-import-release`

**Created**: 2026-12-30

**Status**: Approved by the user, 2026-12-30 (planning requested). Adjusted during planning the same day: items have no note and places no order in the data model, so FR-001 and the US2 test no longer name them; deleted items travel as deletions (Assumptions); SC-004 distinguishes the two photo choices, because compressing a photo takes about a second (research.md)

**Input**: User description: "increment 6", meaning increment 6 of the delivery plan (docs/plans/2026-12-20-where-is-that-plan.md): "Export/import file, accessibility, Android release. Done when: export then import gives identical data; published for testing." It builds on increments 1 to 5: items with photos, nested places, optional compressed sync to Google Drive, optional photo backup and optional encryption. The plan says that changing platform (Android to iPhone) uses an export and import file, since sync stays within one platform.

## Clarifications

### Session 2026-12-30

- Q: At which quality are photos exported? → A: The owner chooses at export: the compressed copies used for the cloud (the default) or the photos as kept on the phone.
- Q: How is the file protected? → A: Optional, off by default, with a passphrase chosen at export, independent of cloud encryption.
- Q: Which test channel? → A: Google Play internal testing.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Save everything to one file (Priority: P1)

The owner wants a copy of everything they recorded that does not depend on any cloud account: to keep it somewhere safe, or to move to another phone or platform. In Settings they choose Export. The app makes one file holding every item, place and photo, then lets them save it or send it to another app (files, email, a computer). It works without a network or an account.

**Why this priority**: it is the only way to move data between Android and iPhone, and the only backup for an owner who never connects a cloud account.

**Independent Test**: with 50 items, 3 levels of places and 30 photos, and the phone in airplane mode, export from Settings; the file is created and can be saved to the phone's files and sent to another app; the data on the phone is unchanged.

**Acceptance Scenarios**:

1. **Given** the owner has items, **When** they choose Export in Settings, **Then** the app states what the file will hold (number of items, places and photos) and its approximate size before it is made; the owner chooses the photo quality, compressed by default or as kept on the phone, and the size follows the choice.
2. **Given** the export runs, **When** it takes more than a moment, **Then** the app shows its progress, the owner can keep using the app, and can cancel it.
3. **Given** the file is made, **When** the owner continues, **Then** they can save it to the phone's files or send it to another app, and the app says plainly that anyone who gets the file can see what it holds, unless it is protected (User Story 3).
4. **Given** the phone is offline, or no cloud account was ever connected, **When** the owner exports, **Then** the export works the same way.
5. **Given** the owner has no items, **When** they open Settings, **Then** Export is shown but cannot be used, and the app says there is nothing to export yet.

---

### User Story 2 - Get everything back from the file (Priority: P1)

On a new phone, an iPhone later, or the same phone after a reinstall, the owner opens the app, chooses Import in Settings and picks the file. The app shows what the file holds, then adds it. Afterwards every item, place and photo is there, exactly as it was when exported, and search finds them.

**Why this priority**: an export is only worth what its import gives back; it is the "done when" of the increment.

**Independent Test**: export from phone A, import on phone B that has no data; compare: every item (name, place, photo, creation and change dates) and every place (name, parent) is identical, and searching for 10 known names finds them.

**Acceptance Scenarios**:

1. **Given** a phone with no data, **When** the owner imports a file, **Then** after the import its items, places and photos are identical to those of the phone that exported it.
2. **Given** the owner picks a file, **When** the app has read it, **Then** it shows what the file holds and when it was made, and nothing changes until the owner confirms.
3. **Given** a phone that already holds data, **When** the owner imports a file, **Then** the app says what will happen to records that exist on both, and for each record kept on both sides the most recent change wins, as with sync between two phones; nothing is deleted that the file does not delete.
4. **Given** the same file is imported twice, **When** the second import ends, **Then** nothing is duplicated.
5. **Given** cloud backup is connected, **When** an import ends, **Then** the imported records sync to the cloud like any other change, compressed, and encrypted if encryption is on.
6. **Given** the import runs, **When** it takes more than a moment, **Then** the app shows its progress, and search and browsing show the imported records only once the import has ended.

---

### User Story 3 - Protect the file (Priority: P2)

The file holds photos of the owner's home and what is in it. Before the file leaves the phone, the owner can protect it so that only someone with the right passphrase can open it. Protection is off by default; the passphrase belongs to that file only and is not the cloud encryption passphrase.

**Why this priority**: a file sent by email or kept on a computer is easily copied; protection limits the harm, but the export is useful without it.

**Independent Test**: export with protection, then try to read the file without the passphrase: no item name, place name or image can be recovered; import it on another phone with the passphrase: the data is identical.

**Acceptance Scenarios**:

1. **Given** the owner protects the export, **When** they choose a passphrase, **Then** the app asks for it twice, refuses one that is too weak with the same rule as encryption (at least 12 characters) and says why.
2. **Given** a protected file, **When** someone imports it, **Then** the app asks for the passphrase; a wrong passphrase changes nothing and says so.
3. **Given** the owner protects the export, **When** the passphrase is confirmed, **Then** the app states that the file cannot be opened without this passphrase and that it cannot be recovered.

---

### User Story 4 - Use the whole app with a screen reader and large text (Priority: P1)

An owner who uses a screen reader, a larger text size or a high-contrast setting can do everything in the app: add, find, move and delete items, organise places, and use every Settings screen, including cloud backup, photo backup, encryption, export and import.

**Why this priority**: the constitution requires screen readers and enlarged text, and the app is about to be published to people other than its owner.

**Independent Test**: with TalkBack on, complete the add, find and move tasks and an export; with the text size at its largest and display size enlarged, open every screen: no text is cut off or overlaps, and every control can be reached.

**Acceptance Scenarios**:

1. **Given** a screen reader is on, **When** the owner moves through any screen, **Then** every control and every photo has a spoken name that says what it is or does, and progress and errors are announced when they appear.
2. **Given** the largest text size, **When** the owner opens any screen, **Then** all text is fully readable, nothing overlaps, and the screen scrolls when it does not fit.
3. **Given** light or dark theme, **When** any text or control is shown, **Then** its contrast meets the usual accessibility level for its size.
4. **Given** any screen, **When** the owner taps a control, **Then** its touch area is large enough to be hit reliably.
5. **Given** a screen reader is on, **When** the owner adds, finds or moves an item, **Then** each task needs no more steps than the tap budget allows, counted as screen reader actions.

---

### User Story 5 - Testers install the app (Priority: P1)

The owner invites a few testers. Each tester follows a link, installs the app on their Android phone from the test channel, and later receives updates without losing their data. The test channel is Google Play internal testing.

**Why this priority**: "published for testing" is the second half of the increment's "done when".

**Independent Test**: a tester who never had the app installs it from the invitation on an Android phone, records an item, then installs the next test version as an update: the item is still there.

**Acceptance Scenarios**:

1. **Given** a tester has the invitation, **When** they follow it on an Android phone, **Then** they can install the app without developer tools or settings changes beyond what the channel itself requires.
2. **Given** a new test version, **When** a tester updates, **Then** their items, places, photos and settings are kept.
3. **Given** the published app, **When** a tester looks at its listing, **Then** it has a name, a short description, screenshots, a privacy statement saying that the app collects no data and runs no server, and a way to contact the owner.
4. **Given** the published app, **When** it is installed, **Then** it asks for no permission beyond those the features use (camera access through the system picker, network for the optional cloud backup).

---

### User Story 6 - A bad file never costs data (Priority: P1)

Files get cut short when copied, come from a newer version of the app, are the wrong kind of file, or the phone runs out of space during an import. None of this loses or mixes up the data already on the phone.

**Why this priority**: there is no server to recover from; an import that half-works could corrupt the only copy.

**Independent Test**: import, in turn, a truncated file, a file with one byte changed, a picture instead of an export, a file from a newer version, and a file whose import is stopped halfway (app closed, phone out of space): each time the data on the phone is exactly as before, and the app says what went wrong.

**Acceptance Scenarios**:

1. **Given** a damaged or truncated file, **When** the owner imports it, **Then** the app says the file is damaged and nothing on the phone changes.
2. **Given** a file that is not an export of this app, **When** the owner picks it, **Then** the app says so and nothing changes.
3. **Given** a file made by a newer version of the app that this version cannot read, **When** the owner imports it, **Then** the app says to update the app first and nothing changes; files from every earlier published version are read.
4. **Given** an import is interrupted (app closed, phone restarted, out of space), **When** the owner opens the app again, **Then** the phone holds exactly the data it had before the import, and the owner can try again.
5. **Given** an export is interrupted or cancelled, **When** it stops, **Then** no partial file is left offered as a valid export.

### Edge Cases

- A photo referenced by an item is missing on the exporting phone (deleted from storage): the export still completes, and the item is exported without a photo; the summary says how many photos were missing.
- An item belongs to a place deleted on the importing phone: the most recent change wins, and if the place is gone the item keeps a place, so that no item is left without a location.
- Not enough free space to make the file: the app says how much space is needed before starting.
- A very large collection (thousands of items, hundreds of photos): export and import keep the app usable and report progress.
- The owner imports while a sync is running: the import waits for the sync to finish, or the sync waits; records are never half-written.
- The file was renamed or its extension was changed: the app recognises an export by its content, not by its name.
- A file exported with deleted records still in their undo period: deleted records are not exported.
- A file from an iPhone (increment 7) or from Android: same format, both are read.

## Requirements *(mandatory)*

### Functional Requirements

**Export**

- **FR-001**: Settings MUST offer Export, which makes one file holding every item, place and photo on the phone, with their names, places, photos, and creation and change dates, and the deletions the phone knows of.
- **FR-002**: Export MUST work offline and without any account.
- **FR-003**: Before making the file, the app MUST show the number of items, places and photos and the approximate size; the owner can cancel.
- **FR-004**: The file MUST be compressed. Photos MUST be included; at export the owner chooses between the compressed copies used for the cloud (the default) and the photos as kept on the phone, and the size shown (FR-003) follows the choice.
- **FR-005**: Once made, the owner MUST be able to save the file to the phone's files or send it to another app.
- **FR-006**: The app MUST state, before the file leaves the phone, whether the file is protected and, if not, that anyone who has it can see what it holds.
- **FR-007**: A cancelled or failed export MUST NOT leave a file that the app or the owner could take for a complete export.

**Import**

- **FR-008**: Settings MUST offer Import, which lets the owner pick a file, shows what it holds and when it was made, and changes nothing until the owner confirms.
- **FR-009**: On a phone without data, importing a file MUST give items, places and photos identical to those of the exporting phone.
- **FR-010**: On a phone with data, import MUST merge: records present on both sides keep the most recent change, records present on one side are kept, and importing the same file again duplicates nothing.
- **FR-011**: Import MUST be all or nothing: if it fails or is interrupted at any point, the phone MUST keep exactly the data it had before.
- **FR-012**: The app MUST recognise an export by its content, refuse files that are not exports, damaged files and files from a newer version it cannot read, and say which case it is.
- **FR-013**: Every later version of the app MUST read files made by every earlier published version.
- **FR-014**: After an import, imported records MUST be found by search and MUST sync to the cloud as ordinary changes when cloud backup is connected.

**Protection**

- **FR-015**: The owner MUST be able to protect an export with a passphrase. Protection is off by default, and its passphrase is chosen at export, independent of cloud encryption. A protected file MUST be unreadable without it, and the same weak-passphrase rule as encryption applies.
- **FR-016**: Importing a protected file MUST ask for its passphrase; a wrong passphrase MUST change nothing.

**Accessibility**

- **FR-017**: Every control, image and status on every screen MUST have a name read by the screen reader, and changes such as progress, errors and undo offers MUST be announced.
- **FR-018**: Every screen MUST remain usable at the largest system text and display size: no text cut off or overlapping, scrolling where content does not fit.
- **FR-019**: Text and controls MUST meet the usual contrast level for their size in light and dark themes.
- **FR-020**: Every tappable control MUST have a touch area of at least the platform's recommended size.
- **FR-021**: The tap budgets MUST hold with a screen reader, counted in screen reader actions.

**Release**

- **FR-022**: The Android app MUST be published on a test channel that invited testers can install from (Google Play internal testing), signed with the project's permanent key so that updates keep their data.
- **FR-023**: The listing MUST include the app name, a short description, screenshots, a privacy statement (no data collected, no server, cloud data only in the owner's own account) and a contact.
- **FR-024**: The published app MUST request no permission that its features do not use.

**Always**

- **FR-025**: All new text MUST be in translation files, and the new screens MUST work in light and dark themes.
- **FR-026**: The tap budgets of increments 1 and 2 MUST be unchanged.

### Key Entities

- **Export file**: one compressed file with a format version, the date it was made, the app version, counts of items, places and photos, the items and places with their dates, and the photos. It may be protected by a passphrase.
- **Import summary**: what a file holds and when it was made, shown before the owner confirms.
- **Test release**: a version of the Android app on the test channel, with its listing and privacy statement.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Export then import on a phone without data gives 100% identical items, places and photos, checked field by field for a collection of 1,000 items, 100 places and 200 photos.
- **SC-002**: Importing the same file twice gives 0 duplicated records.
- **SC-003**: In fault tests (truncated file, changed byte, wrong file, newer version, import stopped halfway, out of space), 0 local records are lost or changed.
- **SC-004**: On the owner's phone, exporting 1,000 items with 200 photos takes under 1 minute with the photos as kept on the phone, and under 4 minutes with compressed photos, since each photo is compressed as for the cloud; importing either takes under 2 minutes.
- **SC-005**: Starting an export takes at most 3 taps from Settings to the share choice; starting an import at most 3 taps from Settings, not counting picking the file.
- **SC-006**: With a screen reader on, a first-time tester completes add, find and move without sighted help; 100% of controls on every screen have a spoken name.
- **SC-007**: At the largest text and display size, 0 screens have cut-off or overlapping text.
- **SC-008**: 100% of text meets the contrast level for its size, and 100% of tappable controls meet the minimum touch size, in light and dark themes.
- **SC-009**: A tester who never had the app installs it from the invitation in under 5 minutes, and an update keeps 100% of their data.
- **SC-010**: The tap budgets of increments 1 and 2 are unchanged.

## Assumptions

- Export and import live in Settings; they are rare tasks and do not need a place on the home screen.
- The file is a single file with an app-specific extension, recognised by its content. Its format is versioned and documented in the plan, since an iPhone version must read it later.
- Import merges rather than replaces: it never deletes records that are only on the phone. An owner who wants an exact copy imports onto a phone without data. A "replace everything" choice is out of scope.
- Deleted items travel as deletions only, without their name or photo, so that an import onto an older copy removes them too. Cloud connection details, encryption keys and device-only choices (such as photos on Wi-Fi only) are not exported. Choices shared between phones (such as photo backup on or off) are not exported either: the importing phone keeps its own.
- The export is never sent anywhere by the app itself: the owner chooses where it goes through the system share and save screens.
- Accessibility is checked with Android's TalkBack, the largest system font and display size, and automated contrast and touch-size checks on every screen; earlier increments already passed these checks for their own screens, and this increment covers the whole app and its new screens.
- The release is for invited testers, not the public; a public release is a later decision. The app version becomes 0.7.0.
- iPhone import of the file is tested in increment 7; this increment ensures the format holds nothing specific to Android.

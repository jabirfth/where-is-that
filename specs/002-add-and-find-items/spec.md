# Feature Specification: Add and Find Items

**Feature Branch**: `002-add-and-find-items`

**Created**: 2026-12-21

**Status**: Approved by the user, 2026-12-21

**Input**: User description: "Increment 1: add an item from a photo, give it a name and a place, find it again by searching, delete a mistake, all offline. Add in 3 taps, find in 1 tap plus typing, data survives restarts and app updates."

## Clarifications

### Session 2026-12-21

- Q: Should deleting items be included now, although the delivery plan puts it in increment 2? → A: Yes, with undo.
- Q: Must every item have a photo, and where does it come from? → A: A photo is required. It comes from the camera (main way) or from the phone's gallery.
- Q: Is the name required, and should the keyboard open after the photo? → A: The name is optional, and the keyboard does not open by itself.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Record an item with a photo (Priority: P1)

The owner puts something away, takes a photo of it with the app, and the item is recorded at once in the place used last time. They can add a name and change the place afterwards, or not at all.

**Why this priority**: recording must cost almost nothing, or the owner will not do it, and nothing can be found later.

**Independent Test**: record three items in a row, then close and reopen the app; all three are there with their photos.

**Acceptance Scenarios**:

1. **Given** the home screen, **When** the owner taps the add button, takes a photo and confirms it, **Then** the item is recorded, using 3 taps, and its screen is shown with the photo and no keyboard.
2. **Given** a previous item was recorded in "Garage shelf", **When** the owner records a new item, **Then** the new item is also in "Garage shelf".
3. **Given** the very first item, **When** it is recorded, **Then** it has no place, and its screen shows "No place" with a way to choose one.
4. **Given** the item screen, **When** the owner taps the name and types "Spare keys", **Then** the name is kept without any save button.
5. **Given** the home screen, **When** the owner chooses to add from the gallery and picks a photo, **Then** the item is recorded the same way, and the photo in the gallery is left unchanged.
6. **Given** the camera is open, **When** the owner cancels it, **Then** nothing is recorded and the home screen is shown again.

---

### User Story 2 - Choose or create the place (Priority: P1)

On the item screen the owner taps the place and either picks one from the list or types a new one. Places are a simple list in this increment; places inside places come with increment 2.

**Why this priority**: an item without a reliable place does not answer "where is that?".

**Independent Test**: record an item, create the place "Attic box 3", then record another item and check that it is placed in "Attic box 3".

**Acceptance Scenarios**:

1. **Given** the item screen, **When** the owner taps the place, **Then** a list shows the places, most recently used first, with a field to type a new one.
2. **Given** the place list, **When** the owner types "Attic box 3" and confirms, **Then** the place is created and given to the item.
3. **Given** a place "Attic box 3" exists, **When** the owner types "attic BOX 3", **Then** the existing place is offered instead of creating a duplicate.
4. **Given** an existing item, **When** the owner opens it, taps the place and picks another one, **Then** the item is moved, using 3 taps from the home screen.

---

### User Story 3 - Find an item (Priority: P1)

The owner wonders where something is, opens the app and types part of its name or of its place. Matching items appear as they type, each with its photo, name and place.

**Why this priority**: finding is the reason the app exists.

**Independent Test**: with 20 recorded items, find a given one by typing three letters of its name.

**Acceptance Scenarios**:

1. **Given** the home screen, **When** the owner taps the search field and types "scre", **Then** "Screwdriver set" appears with its photo and place.
2. **Given** an item named "Décorations de Noël", **When** the owner types "decor", **Then** the item is found, whatever the accents or capital letters.
3. **Given** items in "Garage shelf", **When** the owner types "garage", **Then** all items in that place are shown.
4. **Given** the search field is empty, **When** the home screen is shown, **Then** the most recently recorded or changed items are listed, newest first.
5. **Given** nothing matches, **When** the owner types "xyz", **Then** a message says nothing was found.
6. **Given** a result, **When** the owner taps it, **Then** the item screen opens.

---

### User Story 4 - Delete a mistake (Priority: P2)

The owner recorded something by mistake and deletes it from its screen. For a few seconds they can undo.

**Why this priority**: test photos and mistakes would otherwise stay until increment 2.

**Independent Test**: delete an item and undo, then delete it again and wait; it is gone after a restart.

**Acceptance Scenarios**:

1. **Given** the item screen, **When** the owner taps delete, **Then** the item disappears at once, without a confirmation question, and an undo option is shown.
2. **Given** an undo option is shown, **When** the owner taps it within 5 seconds, **Then** the item is back with its photo, name and place.
3. **Given** the undo time has passed, **When** the app is restarted, **Then** the item and its photo are gone from the app.

### Edge Cases

- The phone has no camera app: adding from the gallery is still possible.
- The phone is short of storage: the item is not recorded and a message says why; no partial item remains.
- The app is closed right after the photo is confirmed: the item is still there when the app reopens.
- An item has no name: it shows as "Unnamed item" and can be found by its place or in the recent items.
- A name or place has only spaces: it is treated as empty.
- A name or place is very long: it is limited to 100 characters, and the screens shorten it with "…" in lists.
- The owner types a place that differs from an existing one only by capitals, accents or surrounding spaces: the existing place is used.
- The text size is at its largest: all screens remain usable.
- A place is no longer used by any item: it stays in the list; removing places comes with increment 2.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The owner MUST be able to record an item from a new camera photo in at most 3 taps from the home screen.
- **FR-002**: The owner MUST be able to record an item from an existing gallery photo.
- **FR-003**: Every item MUST have exactly one photo. A name and a place are optional.
- **FR-004**: A new item MUST be recorded immediately after the photo is confirmed, in the place of the most recently recorded or moved item, with no further step.
- **FR-005**: The app MUST keep its own copy of each photo at the quality captured and MUST never change or delete photos in the phone's gallery.
- **FR-006**: The app MUST access only the photos the owner picks, never the whole gallery.
- **FR-007**: Name and place changes MUST be kept as soon as they are made, without a save action.
- **FR-008**: The owner MUST be able to pick an existing place or create one by typing its name.
- **FR-009**: Place names MUST be unique, ignoring capitals, accents and surrounding spaces.
- **FR-010**: The home screen MUST offer a search field and, while it is empty, the recently recorded or changed items, newest first.
- **FR-011**: Search MUST match the beginning of any word in an item's name or place, ignoring capitals and accents, and MUST update as the owner types.
- **FR-012**: Each result and recent item MUST show the photo, the name (or "Unnamed item") and the place (or "No place").
- **FR-013**: Deleting an item MUST take effect at once, offer undo for 5 seconds, and then remove the item and its photo copy for good.
- **FR-014**: All features MUST work without a network connection and without an account.
- **FR-015**: Items, places and photos MUST be kept when the app is closed, the phone restarts, or a newer version of the app is installed over the current one.
- **FR-016**: All new text MUST be translatable, and all screens MUST follow the phone's theme and text size, and work with a screen reader.

### Key Entities

- **Item**: something the owner wants to find again. It has one photo, an optional name, an optional place, and the time it was recorded or last changed.
- **Place**: where items are stored, such as "Garage shelf". It has a unique name and the time it was last used.
- **Photo**: the app's own copy of the image that shows an item, plus a small version for lists.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Recording an item from the camera takes at most 3 taps, and the item screen appears within 2 seconds of confirming the photo.
- **SC-002**: Finding an item takes 1 tap plus typing, and results appear within 0.5 seconds of each keystroke with 1,000 recorded items.
- **SC-003**: Moving an item to another existing place takes at most 3 taps from the home screen.
- **SC-004**: After 50 items are recorded, a restart and an app update, all 50 items are present with their photos, names and places.
- **SC-005**: In airplane mode, every acceptance scenario of this specification succeeds.
- **SC-006**: The owner records 10 real items in less than 2 minutes.

## Assumptions

- The phone's own camera screen is used, so its controls and look depend on the phone.
- Undo is available only while the message is shown; it does not survive closing the app.
- Lists show at most the 50 most recent items when the search field is empty; search covers all items.
- Search covers names and places only; notes are not part of this increment.
- One owner per phone; nothing is shared or sent anywhere.
- Places inside places, renaming or removing places, and moving several items at once belong to increment 2.
- From this increment on, every new app version can be installed over the previous one without losing data. Versions built during increment 0 must be uninstalled once.

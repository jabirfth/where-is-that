# Feature Specification: Organise Places

**Feature Branch**: `003-organise-places`

**Created**: 2026-12-22

**Status**: Approved by the user, 2026-12-22

**Input**: User description: "Increment 2 from the plan: organise. Nested locations, rename and remove places, move several items. Done when the location path is shown everywhere and an item can be moved in 3 taps."

## Clarifications

### Session 2026-12-22

- Q: When a place is removed, what happens to what it holds? → A: Its items and places move up one level, with undo. Nothing is removed with it.
- Q: Should deleting several items at once be part of this increment? → A: Yes, with one undo for all of them.
- Q: Should browsing the contents of a place be part of this increment? → A: Yes, through the list of places, which is also where places are renamed, moved and removed.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Put places inside places (Priority: P1)

The owner stores things the way their home is laid out: a box on a shelf, in the garage. When choosing a place for an item they can create a place inside another one, and from then on the item shows its full path, such as "Garage › Shelf 2 › Box 3".

**Why this priority**: "Box 3" alone does not say where to go. A full path lets the owner walk straight to the item.

**Independent Test**: create "Garage", then "Shelf 2" inside it, then "Box 3" inside that; give an item the place "Box 3", and check that its full path appears on the item screen, in the recent items and in the search results.

**Acceptance Scenarios**:

1. **Given** the place list on the item screen, **When** the owner opens "Garage" and creates "Shelf 2" there, **Then** "Shelf 2" is created inside "Garage" and given to the item.
2. **Given** an item in "Box 3" inside "Shelf 2" inside "Garage", **When** the item appears on the item screen, in the recent items or in search results, **Then** its place is shown as "Garage › Shelf 2 › Box 3".
3. **Given** a path too long for the screen width, **When** it is shown in a list, **Then** the end of the path stays visible and the beginning is shortened with "…".
4. **Given** places named "Box 1" exist inside both "Garage" and "Attic", **When** the owner looks at the place list, **Then** both are shown, each with its own path, and they are distinct places.
5. **Given** a place "Box 1" exists inside "Garage", **When** the owner types "box 1" while creating a place inside "Garage", **Then** the existing place is offered instead of creating a duplicate.
6. **Given** items in "Box 3" inside "Garage", **When** the owner searches "garage", **Then** those items are found, as are items placed directly in "Garage".
7. **Given** places recorded before this update, **When** the app is updated, **Then** each of them is a top-level place, with the same name and the same items.

---

### User Story 2 - Move an item quickly (Priority: P1)

The owner takes something out of one box and puts it in another. They open the item, tap its place and pick one of the recent places, which are shown with their full paths.

**Why this priority**: moving is the most common change, and the constitution limits it to 3 taps.

**Independent Test**: from the home screen, move an item to a recently used nested place in 3 taps and check its new path.

**Acceptance Scenarios**:

1. **Given** the home screen and an item in the recent items, **When** the owner taps the item, taps its place and taps a recent place, **Then** the item is moved, using 3 taps, and its new full path is shown.
2. **Given** the place list, **When** it opens, **Then** the most recently used places come first, each with its full path, followed by a way to browse all places.
3. **Given** the owner moved an item, **When** they record a new item, **Then** the new item goes to the place the item was moved to.

---

### User Story 3 - Rename, move and remove places (Priority: P2)

The owner's home changes: a box is relabelled, a shelf moves to the cellar, a cupboard is emptied. They can rename a place, put it inside another place, or remove it, and the items follow.

**Why this priority**: without it, a wrong or outdated place name stays forever and misleads the search.

**Independent Test**: rename "Box 3" to "Winter clothes", move "Shelf 2" from "Garage" to "Cellar", then remove "Cellar"; check after each step that every affected item shows the right path and can be found by it.

**Acceptance Scenarios**:

1. **Given** a place "Box 3", **When** the owner renames it "Winter clothes", **Then** every item in it, and in the places inside it, shows the new name in its path at once, and searching "winter" finds them.
2. **Given** a sibling place already has the chosen name, **When** the owner renames a place to that name (ignoring capitals, accents and surrounding spaces), **Then** the rename is refused and a message says why.
3. **Given** "Shelf 2" is inside "Garage", **When** the owner moves "Shelf 2" into "Cellar", **Then** "Shelf 2", the places inside it and all their items now show paths starting with "Cellar".
4. **Given** the owner is moving "Garage", **When** they look at the possible destinations, **Then** "Garage" itself and the places inside it are not offered.
5. **Given** "Cellar" holds items and other places, **When** the owner removes "Cellar", **Then** it disappears at once without a confirmation question, its items and places move up to the place that contained it (or become top-level when it had none), and an undo option is shown.
6. **Given** an undo option is shown after removing a place, **When** the owner taps it within 5 seconds, **Then** the place is back with exactly the items and places it held.
7. **Given** a place is removed and the undo time has passed, **When** the app is restarted, **Then** the place is gone and its former contents are where they were moved to.

---

### User Story 4 - Move several items at once (Priority: P2)

The owner empties a box into another, or files several new items together. They select several items in a list and move them all to one place in a single step.

**Why this priority**: moving ten items one by one costs 30 taps; the owner would give up and the data would go stale.

**Independent Test**: select 5 items in the recent items, move them to "Attic › Box 1", and check that all 5 show that path.

**Acceptance Scenarios**:

1. **Given** the recent items or search results, **When** the owner touches and holds an item, **Then** selection mode starts with that item selected and the number of selected items is shown.
2. **Given** selection mode, **When** the owner taps other items, **Then** they are added to or removed from the selection.
3. **Given** several items are selected, **When** the owner taps move and picks a place, **Then** all selected items are moved there, selection mode ends, and an undo option is shown.
4. **Given** an undo option is shown after a group move, **When** the owner taps it within 5 seconds, **Then** each item returns to the place it had before, even when they came from different places.
5. **Given** selection mode, **When** the owner presses back or clears the selection, **Then** selection mode ends and nothing is changed.
6. **Given** several items are selected, **When** the owner taps delete, **Then** they all disappear at once and one undo option brings them all back with their photos, names and places.
7. **Given** the undo time has passed after deleting several items, **When** the app is restarted, **Then** those items and their photos are gone from the app.

---

### User Story 5 - See what is in a place (Priority: P3)

The owner wonders what is in "Box 3" before opening it. They open the place and see the places inside it and the items stored there.

**Why this priority**: helpful for tidying and for moving several items, but searching by place name already covers the main need.

**Independent Test**: open "Garage" and check that it lists its places and its items; open "Shelf 2" from there and check its contents.

**Acceptance Scenarios**:

1. **Given** the home screen, **When** the owner opens the list of places and taps "Garage", **Then** the places directly inside "Garage" and the items stored directly in it are shown.
2. **Given** a place's contents are shown, **When** the owner taps an item, **Then** the item screen opens; **When** they tap a place, **Then** its contents are shown.
3. **Given** a place's contents are shown, **When** the owner renames, moves or removes it from there, **Then** the change behaves as in User Story 3.
4. **Given** a place's contents are shown, **When** the owner touches and holds an item, **Then** selection mode starts as in User Story 4.
5. **Given** a place holds nothing, **When** its contents are shown, **Then** a message says it is empty.

### Edge Cases

- A place name has only spaces: it is treated as empty and not created or saved.
- A place name is very long: it is limited to 100 characters, as in increment 1.
- Places are nested deeply (10 levels or more): the full path is still shown, shortened from the beginning in lists, and complete on the item screen.
- An item is moved to the place it is already in: nothing changes and no undo is offered.
- A place is removed while it holds a place with the same name as one in its parent: the moved place keeps its name and is distinguished by its contents; both remain usable. (For example, removing "Garage › Box 1" when "Box 1" already exists at the top level gives two top-level places called "Box 1".)
- The owner removes the place used for new items: new items then go to the place that contained it, or to "No place" if it had none.
- The undo option is still shown when the owner makes another change: the earlier undo is no longer offered.
- The app is closed while an undo option is shown: the change stays as it was made.
- Selection mode is active when the owner starts typing a search: the selection is kept for items that are still listed.
- The text size is at its largest: paths remain readable and all actions remain reachable.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: A place MUST be either top-level or inside exactly one other place. There is no fixed limit on nesting depth.
- **FR-002**: The owner MUST be able to create a place inside any existing place while choosing a place for an item.
- **FR-003**: Place names MUST be unique among places that share the same container, ignoring capitals, accents and surrounding spaces. The same name MAY be used under different containers.
- **FR-004**: Wherever an item's place is shown (item screen, recent items, search results, place list), the full path from the top-level place MUST be shown, with "›" between names.
- **FR-005**: When a path does not fit, lists MUST shorten it from the beginning so that the innermost place stays visible; the item screen MUST show the whole path.
- **FR-006**: Search MUST match the beginning of any word in an item's name or in any place of its path, ignoring capitals and accents.
- **FR-007**: Moving one item to a recently used place MUST take at most 3 taps from the home screen. The place list MUST show the most recently used places first, with their paths.
- **FR-008**: The owner MUST be able to rename a place. The new name MUST appear at once in every path that contains it, and search MUST use it.
- **FR-009**: The owner MUST be able to move a place, with everything it contains, into another place or to the top level. A place MUST NOT be moved into itself or into a place it contains.
- **FR-010**: The owner MUST be able to remove a place. Its items and places MUST move up to its container, or become top-level (places) or have "No place" (items) when it has none. The removal MUST take effect at once and offer undo for 5 seconds.
- **FR-011**: The owner MUST be able to select several items in the recent items, search results or a place's contents, and either move them all to one place or delete them all, in one step. Each MUST offer undo for 5 seconds: a move restores each item's previous place, a deletion restores the items with their photos, names and places. After the undo time, deleted items and their photo copies are removed for good.
- **FR-017**: The owner MUST be able to open a list of the top-level places from the home screen, open any place to see the places and items directly inside it, and rename, move or remove a place from there.
- **FR-012**: Places created before this increment MUST become top-level places with their names and items unchanged.
- **FR-013**: New items MUST continue to go to the place of the most recently recorded or moved item; if that place was removed, to the place that contained it.
- **FR-014**: All features MUST work without a network connection and without an account.
- **FR-015**: Places, their nesting and item placements MUST be kept when the app is closed, the phone restarts, or a newer version is installed over the current one.
- **FR-016**: All new text MUST be translatable, and all new screens and actions MUST follow the phone's theme and text size and work with a screen reader, which MUST read the path in order.

### Key Entities

- **Place**: where items are stored. It has a name, an optional containing place, and the time it was last used. Its path is the chain of names from the top-level place down to it.
- **Item**: unchanged from increment 1. It has one photo, an optional name, an optional place, and the time it was recorded or last changed. Moving an item changes only its place.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Moving an item to a recently used place takes at most 3 taps from the home screen.
- **SC-002**: Moving 10 items to the same place takes at most 14 taps: 1 hold, 9 taps to select, 1 to move, at most 3 to pick the place.
- **SC-003**: The full path of an item's place is shown on the item screen, in the recent items and in search results, in 100% of cases where the item has a place.
- **SC-004**: After a rename, move or removal of a place holding 200 items, every affected item shows its new path within 1 second.
- **SC-005**: Search results still appear within 0.5 seconds of each keystroke with 1,000 items in places nested 5 levels deep.
- **SC-006**: After updating from the increment 1 app, 100% of items keep their photos, names and places.
- **SC-007**: In airplane mode, every acceptance scenario of this specification succeeds.
- **SC-008**: The owner reorganises a real box of 10 items into a new nested place in less than 1 minute.

## Assumptions

- The home screen gains a way to reach the list of places; managing places does not need a new main screen beyond what is listed here.
- The path separator "›" is shown on screen; screen readers read the path as a sequence of names.
- Undo after removing a place or moving several items behaves like undo after deleting an item in increment 1: only while the message is shown, and not after the app is closed.
- Selecting several items is available in the recent items, search results and a place's contents. Selecting places, or items and places together, is not part of this increment.
- Removing a place never removes items or photos.
- Notes on items, sorting options and place photos are not part of this increment.
- Cloud sync is not part of this increment; nesting is designed so it can be synced in increment 3 without change for the owner.

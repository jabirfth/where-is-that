# Where Is That Constitution

## Core Principles

### I. Local-First

- Every feature except cloud sync itself MUST work without a network connection or an account.
- The screen MUST read from and write to local storage only; it MUST NOT wait for the network.

Rationale: people look for things in cellars and garages, where there is often no signal.

### II. No Server, User-Owned Data

- The project MUST NOT operate any server or collect any user data, including analytics.
- Cloud data MUST be stored only in the user's own account: Google Drive on Android, iCloud on iOS.

Rationale: it keeps running costs at zero and leaves users in control of private data.

### III. Consent Before Anything Leaves the Phone

- Cloud sync MUST start only after the user connects their account.
- Photo sync and encryption MUST each be a separate choice, off by default.
- A screen that can lead to data loss MUST state the consequence in plain words before the action.

Rationale: photos of a home and its contents are sensitive.

### IV. Minimal Interaction

- Adding an item MUST take at most 3 taps, finding one at most 1 tap plus typing, and moving one
  at most 3 taps.
- First launch MUST have no mandatory step.
- Reversible actions MUST offer undo instead of a confirmation dialog.
- A change that exceeds a tap budget MUST NOT be merged without amending this constitution.

Rationale: the app is useful only if recording an item costs less effort than losing it.

### V. Compact by Default

- All application data sent to the cloud MUST be compressed on the device during sync.
- When encryption is enabled, compression MUST happen before encryption.
- Unchanged data MUST NOT be uploaded again.

Rationale: it saves the user's cloud storage and mobile data.

### VI. Test-First Where Data Is at Risk

- Merge, compression, encryption, database migration and export/import code MUST have failing
  tests written before the implementation.
- Every acceptance scenario MUST have an automated test, or a written manual check when
  automation is not possible.

Rationale: with no server there is no backup to recover from a defect.

### VII. Free and Open Source

- Every dependency bundled through the package manager MUST have an OSI-approved licence and
  MUST NOT be GPL or AGPL.
- The only accepted proprietary components are the platform SDKs and services needed for
  Android, iOS, Google Drive and iCloud.

Rationale: the project stays free to use and can still be published in both app stores.

## Technical Constraints

- One Flutter codebase serves Android and iOS. Android is released first.
- Platform-specific cloud code MUST stay behind the single cloud storage interface.
- Both platforms MUST compile on every merge, even before iOS is released.
- User-visible text MUST be kept in translation files.
- The app MUST support light and dark themes, screen readers and enlarged text.

## Development Workflow

1. Each increment has its own branch and its own specification in `specs/`.
2. No feature code is written before the user approves the specification.
3. The order is: specify, user review, plan, tasks, implement, demonstrate on a phone, merge.
4. A merge requires passing analysis, tests, both platform builds and the licence check.
5. Each increment MUST leave an installable Android app.

## Governance

This constitution takes precedence over other project documents. An amendment requires the user's
approval, a stated reason and a version change: MAJOR when a principle is removed or redefined,
MINOR when one is added or extended, PATCH for wording. Every implementation plan MUST check
compliance with each principle and justify any exception in writing.

**Version**: 1.0.0 | **Ratified**: 2026-12-20 | **Last Amended**: 2026-12-20

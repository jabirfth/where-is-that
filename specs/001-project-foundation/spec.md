# Feature Specification: Project Foundation

**Feature Branch**: `001-project-foundation`

**Created**: 2026-12-20

**Status**: Approved 2026-12-20

**Input**: User description: "Increment 0: an empty app that installs on an Android phone, with automatic checks proving that every change keeps both the Android and iOS versions buildable."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Install and open the app (Priority: P1)

The owner installs the app on an Android phone and opens it. It shows the app name and a short message saying that nothing has been recorded yet.

**Why this priority**: It proves that the whole path from source code to a real phone works. Every later increment depends on it.

**Independent Test**: Install the app file on a phone in airplane mode and open it.

**Acceptance Scenarios**:

1. **Given** a phone without the app, **When** the owner installs and opens it, **Then** the home screen appears with the app name and the empty message, with no account, permission or welcome step.
2. **Given** the phone is in airplane mode, **When** the owner opens the app, **Then** the same home screen appears with no error.
3. **Given** the phone uses its dark theme, **When** the owner opens the app, **Then** the home screen is dark and its text stays readable.

---

### User Story 2 - Every change is checked automatically (Priority: P2)

When a change is proposed, the project checks by itself that the code is sound, that tests pass, and that the Android and iOS versions can still be built.

**Why this priority**: The iOS version cannot be tested on a device for now, so automatic builds are the only early warning.

**Independent Test**: Propose one valid change and one with a deliberate fault, then compare the results.

**Acceptance Scenarios**:

1. **Given** a valid change, **When** it is proposed, **Then** all checks pass and an installable Android file can be downloaded from the result.
2. **Given** a change with a failing test, **When** it is proposed, **Then** the result is marked as failed and names the failing check.
3. **Given** a change that breaks only the iOS version, **When** it is proposed, **Then** the result is marked as failed.

---

### User Story 3 - Only allowed licences enter the project (Priority: P3)

When a change adds a component, the project verifies that its licence is free and allowed.

**Why this priority**: Free licences are a project rule, and a late discovery would be costly to fix.

**Independent Test**: Propose a change that adds a component with a forbidden licence.

**Acceptance Scenarios**:

1. **Given** a component with a forbidden or unknown licence, **When** the change is proposed, **Then** the check fails and names the component.
2. **Given** only allowed licences, **When** the change is proposed, **Then** the check passes.

### Edge Cases

- The phone runs an Android version that is too old: installation is refused by the phone, and the minimum version is stated in the project documentation.
- The phone uses the largest text size: the home screen text stays complete and readable.
- The iOS check cannot start because the build service is unavailable: the change is not considered valid until the check has run.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The app MUST install on a supported Android phone from a single file.
- **FR-002**: The app MUST open on a home screen showing its name and an empty message.
- **FR-003**: The app MUST request no permission and no account.
- **FR-004**: The app MUST follow the phone's light or dark theme and its text size.
- **FR-005**: All visible text MUST be stored so that another language can be added without changing the screens.
- **FR-006**: Every proposed change MUST be checked automatically for code quality, tests, Android build, iOS build and licences.
- **FR-007**: A failed check MUST identify which check failed.
- **FR-008**: Each successful check MUST provide an installable Android file.
- **FR-009**: The project MUST include its own licence and instructions for building and running the app.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The owner reaches the home screen with one tap on the app icon and no further step.
- **SC-002**: The home screen appears within 3 seconds on the owner's phone.
- **SC-003**: 100% of proposed changes receive a result for all five checks.
- **SC-004**: Three deliberate faults (failing test, broken iOS build, forbidden licence) are all detected.
- **SC-005**: By following only the written instructions, a developer with the required tools installed can build and run the app.

## Assumptions

- Recording and searching for items are out of scope; they belong to the next increment.
- The iOS version is only built, not installed or run, until an Apple account and an iPhone are available.
- The app name is "Where Is That" and its first language is English.
- The project licence is Apache-2.0.
- The app's permanent identifier is `com.ilfaitout.whereisthat` on both platforms.
- The automatic checks run on the owner's public repository, https://github.com/jabirfth/where-is-that. Being public keeps iOS checks free.
- The owner has an Android phone for the demonstration.

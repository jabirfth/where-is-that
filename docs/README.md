# Documentation index

Read this first, then open only the documents your task needs.
Status: active, done, or replaced.

## Plans

| Document | Purpose | Status |
|---|---|---|
| [2026-12-20-where-is-that-plan.md](plans/2026-12-20-where-is-that-plan.md) | Technologies, architecture, spec-driven flow and increments 0 to 7 | active |

## Analysis

| Document | Purpose | Status |
|---|---|---|
| [2026-12-20-windows-android-toolchain.md](analysis/2026-12-20-windows-android-toolchain.md) | Tool versions and locations, and the fix when an Android package is "not found" | active |
| [2026-12-24-google-cloud-setup.md](analysis/2026-12-24-google-cloud-setup.md) | Google Cloud project, OAuth clients, SHA-1 fingerprints and which client ID the app uses | active |
| [2026-12-30-emulator-integration-tests.md](analysis/2026-12-30-emulator-integration-tests.md) | Android emulator setup, the integration test script, and the Argon2id and photo compression metrics | active |

## Release

| Document | Purpose | Status |
|---|---|---|
| [play-listing.md](release/play-listing.md) | What to enter in Play Console: listing, screenshots, content rating, Data safety, permissions | active |
| [internal-testing.md](release/internal-testing.md) | Owner steps to publish on Google Play internal testing, signing with the permanent key, later versions | active |
| [PRIVACY.md](../PRIVACY.md) | Privacy statement, the page behind the Play privacy policy link | active |

## Specifications

Managed by Spec Kit, outside this folder.

| Document | Purpose | Status |
|---|---|---|
| [constitution.md](../.specify/memory/constitution.md) | Project rules that every increment must respect | approved 2026-12-20 (v1.0.0) |
| [001-project-foundation](../specs/001-project-foundation/spec.md) | Increment 0: installable empty app and automatic checks | approved 2026-12-20; done, merged 2026-12-20 (pull request 1) |
| [002-add-and-find-items](../specs/002-add-and-find-items/spec.md) | Increment 1: record, place, find and delete items, offline | approved 2026-12-21; [plan](../specs/002-add-and-find-items/plan.md) and [tasks](../specs/002-add-and-find-items/tasks.md); done, merged 2026-12-22 (pull request 5) |
| [003-organise-places](../specs/003-organise-places/spec.md) | Increment 2: nested places, rename, move and remove places, see what a place holds, move or delete several items | approved 2026-12-22; [plan](../specs/003-organise-places/plan.md) and [tasks](../specs/003-organise-places/tasks.md); done, merged 2026-12-23 (pull request 7) |
| [004-cloud-sync](../specs/004-cloud-sync/spec.md) | Increment 3: compressed sync of items and places to the owner's Google Drive, restore after reinstall, two phones in step | approved 2026-12-24; [plan](../specs/004-cloud-sync/plan.md) and [tasks](../specs/004-cloud-sync/tasks.md); done 2026-12-25: phone checks passed; merged 2026-12-26 (pull request 8) |
| [005-photo-sync](../specs/005-photo-sync/spec.md) | Increment 4: optional compressed photo backup to Google Drive, photos on a second phone and after a reinstall | approved 2026-12-26; [plan](../specs/005-photo-sync/plan.md) and [tasks](../specs/005-photo-sync/tasks.md); implemented 2026-12-26; amended 2026-12-27 (choice sent at once, download offer FR-022); phone checks passed 2026-12-27, done; merged 2026-12-27 (pull request 9) |
| [006-cloud-encryption](../specs/006-cloud-encryption/spec.md) | Increment 5: optional encryption of the cloud copy, passphrase and recovery code, new phone, switch off | approved 2026-12-29; [plan](../specs/006-cloud-encryption/plan.md) and [tasks](../specs/006-cloud-encryption/tasks.md); implemented 2026-12-29, phone checks passed 2026-12-30, merged |
| [007-export-import-release](../specs/007-export-import-release/spec.md) | Increment 6: export and import file, accessibility of the whole app, Google Play internal testing | approved 2026-12-30; [plan](../specs/007-export-import-release/plan.md) and [tasks](../specs/007-export-import-release/tasks.md); implemented 2026-12-30, waiting for the phone checks and the first internal testing upload |

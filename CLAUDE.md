# Where Is That

Flutter app to photograph belongings, record where they are stored, and find them again. No server. Android first, iOS later.

## Project facts

- App identifier (Android and iOS): `com.ilfaitout.whereisthat`
- Repository: https://github.com/jabirfth/where-is-that (public: never commit secrets, keystores or personal data)
- Commit author: `jabirfth <jabirfth@users.noreply.github.com>`, already set in this repository's git config
- Flutter: `C:\dev\worktools\flutter\bin` (not on PATH)
- The JDK 17 and Android SDK paths are stored in Flutter's settings. If an Android package is "not found", see `docs/analysis/2026-12-20-windows-android-toolchain.md`
- Docker Desktop is installed (`%LOCALAPPDATA%\Programs\DockerDesktop\resources\bin\docker.exe`, not on PATH) and may be used for tests and local runs when useful. It cannot build iOS.

## Documents

- At the start of a task, read `docs/README.md` and open only the documents the task needs.
- Store every plan in `docs/plans/` and every analysis or research result worth keeping in `docs/analysis/`, named `YYYY-MM-DD-topic.md`.
- Update the index and status in `docs/README.md` whenever a document is added, finished or replaced.
- Spec Kit files stay in `specs/` and `.specify/`.

## Models and sub-agents

The user has approved using sub-agents with lighter models in this project:

- Mechanical tasks (renames, boilerplate, formatting, running checks): `haiku`.
- Code analysis, discovery, web research: `haiku` for lookups, `sonnet` when judgement is needed. Ask for a short summary.
- Specs, architecture, sync and encryption code, final review: main session model.

Do a one-line edit or single lookup directly; a sub-agent would cost more.

## Git

- The user allows pushing branches to `origin` and opening pull requests for this project without asking each time.
- Pull requests opened only for a test must be closed, and their `test/` branches deleted, once the check is done.
- After a branch is merged into `main`, always delete it on GitHub and locally (`gh pr merge --delete-branch`).
- Ask before merging, force-pushing, deleting an unmerged branch or changing repository settings.
- `gh` is in `C:\Program Files\GitHub CLI` (not on PATH) and is signed in as `jabirfth`.
- If a CI job fails on a download or network error, re-run that job once before investigating.
- Every commit goes through `.githooks/pre-commit`, which checks for sensitive data. Never skip it with `--no-verify`. If it refuses a commit, remove the data; if it is a false alarm, ask the user.
- In a new clone, run `git config core.hooksPath .githooks` first.

## Workflow

- Each increment follows: specify, user review, plan, tasks, implement, demo. Write no feature code before the user approves the spec.
- Everything uploaded to the cloud is compressed during sync, on the device, before optional encryption.
- Use only free, open-source dependencies, and no GPL.

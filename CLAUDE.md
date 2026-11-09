# Vesper

This file is the project's brain. It holds what is locked and links to everything else. It is read first in every session, and it stays short: anything long lives in `docs/` and is linked from the end of this file.

## Shakedown (remove when Stage 1 exits)

Commit in small steps. Run `flutter analyze` and `flutter test` before calling work done, and read the result before committing. Ask before adding a dependency. Don't refactor the importer or database without a reason recorded in an ADR.

## What this project is

Vesper is a very fast, local-first IPTV player for your own account, aiming to be the best one there is. Its core idea is the brain: you say what you want ("warriors"), and it works out where to watch it, even when the provider's guide is incomplete. It includes no channels or content. The owner is the first user. Windows comes first, then Android TV, Google TV and Fire TV, with iOS later.

## Non-negotiable rules

1. Nothing from Theia's binary, assets or private endpoints enters this repo. That includes the schema, routes and module layout recovered in the old prototype, now `D:\Vesper\old-prototype`, which stays private. Screenshots from the owner are a feature reference only: no pixel matching, no reused logo, name or colors.
2. No reverse engineering of Theia or any other app.
3. Provider passwords and portal MAC addresses go only in the OS keystore, never in SQLite, logs, test fixtures or commits. Stream URLs hold the password, so they are built at play time and never stored or logged.
4. Claude never reads, enters or tests with the owner's real login, and never contacts the provider with it. Playback testing uses a local fake provider and public test streams. The owner's catalog may be read only when the owner asks for that task: read-only, on a temporary copy where a Store is needed, with the source's host and username never read or printed, and the copy deleted afterwards.
5. Never repeat the provider's hostname, in chat, docs, code or commits.
6. Vesper ships no channels, playlists or provider recommendations.
7. No VPN settings, names or recommendations: "we don't recommend or give out VPN". A source that needs a private network is detected and worded, nothing more.
8. Every failure names its specific reason in plain words. Raw error text never reaches a screen or the log, because it can quote a link holding a password. All wording lives in `lib/core/sources/failure.dart`.
9. Nothing leaves the device beyond what [SECURITY.md](docs/SECURITY.md) lists. No telemetry, accounts, sync or premium tiers.
10. Heavy work runs off the UI isolate. No screen loads an unpaged channel list.
11. The brain shows why it chose a channel and how sure it is. It never opens a guessed channel full screen without the user pressing Watch. A game page may preview its best feed muted by itself, which the owner chose.
12. The owner tests on their own desktop. No simulated clicks, keys or clipboard changes, and no closing or restarting Vesper, unless the owner asks or it is truly needed.
13. A failed test blocks a commit. Read the output; don't chain a commit after a test run. Never push `main` or `preview/launch-prep` without the owner's OK.
14. The player stays as it is (owner, 2026-11-07, after matches played without freezes again). `lib/core/engine.dart` and how it opens, buffers, checks for stalls and reconnects do not change unless the owner asks for that change by name. Other work never touches it along the way.

## Stack (locked)

Flutter 3.47.9 stable, Dart 3.13.7. `media_kit` 1.2.6 over libmpv for playback. `sqlite3` 3.8 with FTS5 and raw SQL, schema version 12 (ADR 0012, 0018). `go_router` 18. `window_manager` 0.5. `flutter_secure_storage` 11. `webview_windows` 0.4, only for game highlights (ADR 0014). `http`, `crypto`, `qr`, `path_provider`. Windows builds use `--profile --no-tree-shake-icons`, because some icons come out blank without that flag. Any change here needs an ADR.

## Engineering conventions

- **Modularity:** `lib/core` holds logic and never imports Flutter widgets or `screens`. `lib/core/brain` holds intelligence, `lib/core/data` holds one Store extension per area, and `lib/core/sources` holds provider clients and text reading. `lib/screens` holds one file per area, and `lib/ui` holds shared widgets and tokens. Split a file past about 500 lines. 16 files are over today, listed in [BACKLOG.md](docs/BACKLOG.md), and none may grow further without a split.
- **Centralized resources:** design tokens, colors, text styles, `Glass0`, `Pane0`, `Card0` and motion live in `lib/ui/look.dart`. What a device can afford is `Budget` in `lib/core/device.dart`. Settings that code with no Store needs are in `lib/core/knobs.dart`. Commands and their keys are in `lib/core/data/key_data.dart`.
- **Single definitions:** text normalizing is `norm()`, search queries are `searchTerms()` and display names are `plainLabel()`, all in `sources/normalize.dart`. Title reading is `readTitle()` in `sources/titles.dart`. The channel row is `channelSql()`, and every channel list reads through `channelRows()`. Failure wording is `failure.dart`. Match scores are `brain/scores.dart`, leagues and sports `brain/teams.dart`, networks `brain/networks.dart`, the score feed `brain/scoreboard.dart`. mpv options are `PlayerPrefs.engineProps()`. Schema and migrations are `lib/core/db.dart`. Tables that belong to a person are `personTables`.
- **Files:** new screens go in `lib/screens`, data access in a Store extension in `lib/core/data/`, tests in `test/`. Timing benchmarks go in `test/bench/`, named `*_bench.dart` so a normal run skips them.
- **Dependencies:** `screens` may use `core` and `ui`. `core` never imports `screens` or `ui`. All data access goes through `Store`, except isolates, which open their own connection.

## Decision tiers

- **Tier 1, just do it:** naming, small refactors inside a file, copy tweaks, equivalent library calls. Log in the report.
- **Tier 2, do it and flag it:** match score values, timeouts, buffer lengths, ranking order, default layouts, window breakpoints. Flag as easy to reverse, and say how.
- **Tier 3, stop and ask:**
  - Adding a paid service, a new data provider or any dependency.
  - Sending anything off the device that [SECURITY.md](docs/SECURITY.md) does not list.
  - Changing how credentials are stored, or how stream URLs are built.
  - Adding accounts, sync, telemetry, or anything like VPN routing.
  - A schema change with no migration, or a migration that can lose user data.
  - Anything that touches what a Kids profile can see.
  - Publishing to a store, or pushing a protected branch.
  - Anything touching rules 1 to 9, or breaking a convention above.

## Session start protocol

1. Run `git fetch` and pull the branch if a remote exists, then read the latest entry in [FOUNDER_NOTES.md](docs/FOUNDER_NOTES.md).
2. Read this file, then [ROADMAP.md](docs/ROADMAP.md), [BACKLOG.md](docs/BACKLOG.md) and the end of [PROGRESS.md](docs/PROGRESS.md).
3. Read [ARCHITECTURE.md](docs/ARCHITECTURE.md), then whichever linked doc and ADRs the task touches. Only then start work.

Ending a session or switching machines: commit, push the branch, and add a dated handoff to `FOUNDER_NOTES.md`.

## End-of-task report

What was built. Tier 1 decisions. Tier 2 flags with how to reverse them. Tier 3 questions. Test and analyze status. What is untested. What to review first. Suggested next step. Write it in plain words: the owner is not reading code.

## Linked documents

| Doc | Holds |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | The pieces and how they connect |
| [ROADMAP.md](docs/ROADMAP.md) | Stages, what is done, what is next, what is deferred |
| [BACKLOG.md](docs/BACKLOG.md) | Work not yet scheduled, and what we won't do |
| [PROGRESS.md](docs/PROGRESS.md) | Running milestone log |
| [FOUNDER_NOTES.md](docs/FOUNDER_NOTES.md) | Dated handoffs between sessions and machines |
| [PLAN.md](docs/PLAN.md) | The planning template, phase by phase, and open questions |
| [adr/](docs/adr/README.md) | Every locked decision, one file each |
| [SECURITY.md](docs/SECURITY.md) | Threat model, secrets, and what leaves the device |
| [DATA.md](docs/DATA.md) | Database tables and the rules for changing them |
| [DESIGN.md](docs/DESIGN.md) | Look and feel, and the patterns to reuse |
| [RUNBOOK.md](docs/RUNBOOK.md) | Build, test, logs, diagnosing problems, recovery |
| [GLOSSARY.md](docs/GLOSSARY.md) | Words this project uses |
| [TV.md](docs/TV.md) | The TV build |

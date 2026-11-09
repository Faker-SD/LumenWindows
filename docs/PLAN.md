# Vesper plan

This follows the owner's project planning template, phase by phase. The owner chose to start building straight away, so the phases were never walked in order at the start. This fills them in from what has been decided since. Each required topic is either answered or marked **open**, so nothing is hidden as an assumption. Open topics are collected at the end.

## Summary

Vesper is a very fast, local-first IPTV player for your own account. Its difference is intelligence: search for a team, show or channel and it finds where to watch, even when the provider's guide has gaps. The Windows app runs today and has loaded a real account of about 293,000 items.

## Phase 0: concept

A desktop and TV app, used first by the owner. It is an original work, built from scratch. Other players are a reference for what users can do, never for how they are built.

## Phase 1: problem and outcomes

- **Problem:** IPTV guides match a fraction of channels, and event channels often have no guide data, so searching "warriors" in most players finds little. Big accounts also load slowly.
- **Users:** the owner first. Wider release is **open**.
- **Success:** type a team and reach the right live game in one press, most of the time, with a clear reason shown. Accounts of 50,000 or more channels load quickly and scroll smoothly. The owner's stated bar is the best IPTV player there is.
- **Done for V1:** a Windows app that adds an account every common way, and shows Live, Guide, Sports, Movies, Series, Search and Player, with the brain working on real accounts.
- **Monetization:** **open**. Premium tiers are ruled out in any case, see [BACKLOG.md](BACKLOG.md).

## Phase 2: constraints

- **Budget:** none set. No paid services are in use. A monthly ceiling is **open**.
- **Timeline:** self-paced, no hard date.
- **IP and licensing:** an original work. Other apps' terms ban reverse engineering, so nothing derived from another binary is used, and the earlier repo, now at `D:\Vesper\old-prototype`, stays private. Every direct Dart dependency is MIT or BSD, checked from the package cache on 2026-11-01. The prebuilt libmpv and FFmpeg shipped on Windows are **open**: their license terms must be checked before any public release.
- **Privacy:** the library stays on the device, see [SECURITY.md](SECURITY.md). No regulated data is handled. The user's own login is the sensitive item.
- **Security and access:** a single-user desktop app with local profiles. See the threat model in [SECURITY.md](SECURITY.md).

## Phase 3: architecture and tech

- **Language and runtime:** Dart and Flutter, locked in [CLAUDE.md](../CLAUDE.md).
- **Persistence:** local SQLite with FTS5, one main file and one file per profile. See [DATA.md](DATA.md).
- **Hosting:** none. It runs on the user's device.
- **Integrations:** the user's provider, ESPN's unofficial scoreboard feed, and TMDB with the user's own key. The ESPN feed can change without warning, which is **open** for a public release.
- **Security architecture:** OS keystore for secrets, URLs built at play time, log redaction. See [SECURITY.md](SECURITY.md).
- **Engineering conventions:** locked in [CLAUDE.md](../CLAUDE.md).

The stack came from building and testing rather than a formal comparison. Each lasting choice is in an [ADR](adr/README.md).

## Phase 4: staged rollout

See [ROADMAP.md](ROADMAP.md) for stages, scope and exit criteria.

## Phase 5: maintenance and ownership

- **Ownership:** the owner, working with Claude Code.
- **Observability:** `logs/vesper.log` on the device, with redaction, and a report the user can save from Settings. It now records each pause to buffer. Crash reporting for a public release is **open**, and could not be telemetry by default.
- **Dependencies:** updated deliberately, not continuously. Rerun playback checks after any `media_kit` change.
- **Backup and recovery:** see [RUNBOOK.md](RUNBOOK.md). The code is in the private GitHub repo `Anarr9/vesper-player`.
- **End of life:** none foreseen.

## Phase 6: deliverable

Plan, repo and working build, driven by Claude Code from `CLAUDE.md`.

## Phase 7: execution

Under way. The brain is [CLAUDE.md](../CLAUDE.md), and every doc hangs from its linked list.

## Open topics for the owner

1. **Personal or public?** This decides licensing work, store listings, and whether a licensed sports feed is needed.
2. **Monthly budget**, if any, for paid data such as licensed schedules.
3. **Samsung and LG:** these need a separate web app. Android TV and Google TV come first, by the owner's choice.
4. **Light theme:** wanted or not? It would touch every screen.
5. **Automatic tuner search:** today a tuner's address is typed. Searching the network is a new behavior.
6. **Live score feature:** on hold at the owner's request.
7. **Links holding a token:** should Vesper refuse M3U links with an embedded token, or accept them with a warning? They are stored as given today.

## Decided

- **TMDB:** approved for richer title pages. It stays off until the owner pastes their own free key in Settings, no key is bundled, and only titles and years go to themoviedb.org, one title at a time, when its page opens.
- **VPN:** no settings, names or recommendations, see [ADR 0009](adr/0009-no-vpn-features.md).

## Deferred on purpose

Accounts and sync, cloud services, casting, VPN routing, Samsung and LG, Apple TV, iOS.

## Starting a new session

Read `CLAUDE.md` first and follow its session start protocol. The current stage is Stage 1 in [ROADMAP.md](ROADMAP.md). Take the next task from [FOUNDER_NOTES.md](FOUNDER_NOTES.md), stop for review once it runs, and stop and ask on any Tier 3 trigger, above all anything touching credentials, what leaves the device, or the schema.

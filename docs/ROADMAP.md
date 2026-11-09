# Roadmap

What is done, what is next, and what is deferred. Each stage ends on a test that can be checked.

## Stage 1: Windows core (now)

- [x] Fast import, database, core screens
- [x] Video plays in the Windows app
- [x] Brain: team search, game finder, guide linking, learning
- [x] Every way to add a source: link, Xtream login, portal, tuner, file, backup, QR
- [x] Review the owner's screenshots for missing features
- [x] Fix slow start on heavy HLS streams
- [x] Recording, scheduled and from the player, saves a playable file
- [x] A real account imports in full: about 293,000 items in about 2 minutes, added by the owner
- [ ] Confirm the buffering fix on a real stream, using the log's pause lines
- [ ] Test the brain on the real account and tune its scores
- [ ] Owner click-through of Multi, Review matches and Clean up
- [ ] Decide how playlist links containing tokens are stored

**Exit when:** searching a team on the real account reaches the live game, and live channels hold without repeated pauses.

## Stage 2: everyday use

Mostly built: guide overlay in the player, stream stats, mini player, scheduled recording, match review, feed switching on failure, themes, keyboard map, profiles, sports favorites. What is left is in [BACKLOG.md](BACKLOG.md).

**Exit when:** the owner uses Vesper as their everyday player for two weeks with no blocking bug.

## Stage 3: TV

Android TV, Google TV and Fire TV: remote navigation, focus handling, large-screen layouts, a performance pass on low-end devices. Built and tested by key on Windows. The APK has not been built, which needs the owner's OK to install Android tools. See [TV.md](TV.md).

**Exit when:** the full flow works with only a remote on a real device.

## Stage 4: release decisions

Depends on the open topics in [PLAN.md](PLAN.md): license terms for the bundled libmpv and FFmpeg, a licensed sports data source, store listings, an installer, and crash reporting.

**Exit when:** the owner decides, and every open topic has an answer.

## Movies & Shows (alongside the stages)

Films and series through Stremio addons, in a look after Nuvio, on PC and TV together. Phase 1, addons and browsing, is being built. Then streams and the player, the series flow (up next, Continue watching, library), IPTV movies and series inside, and extras (trailers on hover, skip intro, Trakt, accounts). See [movies/design.md](movies/design.md) and ADR 0016.

## Deferred on purpose

iOS, Apple TV, Samsung and LG, casting, accounts and sync.

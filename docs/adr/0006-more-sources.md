# ADR 0006: Portal and tuner sources, and guides that stand alone

Date: 2026-11-01. Status: accepted.

## Context

The owner wants every way of adding a source, and any source to carry a guide of its own choosing. Until now a source was an Xtream account or an M3U, and a guide link could only be attached to a playlist.

## Decisions

**Stalker portals are a source type, `portal`.** The address goes in `source.host`, with `username` empty. The MAC address does the job of a password, so it gets a password's treatment: keystore only, under the same `source-<id>` key, and sent only in the Cookie header. It never appears in a URL, so an error that quotes a URL cannot leak it. `source_page` never shows it, and the edit form never reads it back.

Stream links are made by `create_link` when playback asks, and never stored, as with Xtream. A channel's `cmd` is not always harmless: `ffmpeg http://localhost/ch/12_` names a channel, while one with a real host or a query can hold a token. Only the harmless form is kept, in `item.ext`. Others are read again into memory the first time one is played. This costs a full channel list on the first play of a session on such a portal, and it is the price of keeping tokens off the disk.

Live channels only. VOD means a second protocol surface with paged lists and per-title link creation. It did not come cheaply, so it waits for someone with a real portal to test against.

**This code has never met a real portal.** It follows the public protocol and was tested only against a fake server written from the same notes. Rule 4 forbids testing with a real login, so this stays true until an owner with their own portal tries it. Expect differences. In particular, a portal may want the MAG user agent on the stream itself, a link may be single use, which would break reconnecting and recording, and `hlsWorthProbing` may spend a one-time link on its extra request. Stream requests carry no special headers today.

**Antenna tuners are a source type, `tuner`.** Vesper reads `discover.json` and `lineup.json` from the address the user typed. It never scans the network: a scan would be a new kind of traffic for a feature that works with one typed address. `DeviceAuth` in `discover.json` is read past and kept nowhere. Copy-protected channels are left out, since a player can't decode them. `TunerCount` becomes the stream limit.

**Guides have their own table, `source_guide`, and `source.guide_url` is gone.** A source needs any number of them, each with its own status. Its row is one the importer can read for itself, so `ImportJob` no longer carries a guide link. The guide a provider or playlist names is never stored, because that link can hold the password. It is fetched fresh, and only its result lands in `source`.

Removing a guide leaves its listings until they end. `listing` is keyed by guide id, so nothing records which guide brought a row. The screen says so.

**A source's guide time is a map of guide ids, not a column on listings.** Listings belong to a guide id and can be shared by sources, so a per-source time can't be stored on them. Rewriting them would break the rule that stored listings are never rewritten. `guide_offset` holds the shift for every guide id a shifted source's channels use. The temp `listing` view and `channelSql` both join it, so every read still sees shifted times with no change to its SQL.

The cost is a known limit: two sources sharing a guide id share its times, and the lowest source id wins. The screen says this too.

**Suggestions are stored, not computed per row.** The tabs and their counts need to know which of 60,000 channels have a suggestion, and that takes a fuzzy search of the guide for each one. `guide_hint` holds the best one, worked out on the import isolate. Everything else is then SQL. A database from before this has no hints, so the review screen builds them off the UI isolate the first time it opens. `item.no_guide` exists for the same reason: the regular expression behind `needsNoGuide` can't run in SQL.

**Private addresses change wording only.** When nothing answers at an address that looks private or VPN-only, the failure says to connect to that network first. It is a guess from the text of the address, so it never blocks anything: a tuner lives on a private address and just works. Vesper has no VPN settings, names no VPN and recommends none.

## Consequences

- Migration 8 moves `source.guide_url` into `source_guide`, drops the column, and adds what this needs.
- `Store._urls` now checks the source type, because a portal and a tuner have a host and are not Xtream accounts.
- Importing ends with a step that takes seconds on a big library: about 10 seconds for 60,000 channels on a worst-case fixture in a debug build. It runs on the import isolate and channels are already usable.
- `refreshDue` now runs every 10 minutes rather than hourly, so a guide on a short interval and the next refresh time on screen stay honest.

## Left out

- Network scanning for tuners.
- VOD from portals.
- A portal that also wants a login. It is detected and explained rather than supported.
- Hiding groups for another country by default when a source is added. Hiding what someone paid for without asking is the wrong default, so Choose groups starts with everything showing.

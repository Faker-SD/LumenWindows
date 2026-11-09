# ADR 0012: Clips through a local relay

## Status

Accepted, 2026-11-02, by the owner, who chose the relay over replacing the video engine. Built for Windows and Android TV; Samsung TVs have no clips.

## Context

The owner wants Clip: save the last moments of a live channel, as some TV providers do, apart from Recordings. The obvious way is mpv's `dump-cache`, which writes part of the rewind buffer to a file. It was tried on the bundled libmpv with a public test stream: the command is accepted and writes nothing, and mpv's log says `recorder: Output format not found`. The libmpv that media_kit ships is built for playback only, with no muxers, which is also why `lib/core/recorder.dart` exists. A second connection to keep a copy would break one-stream accounts. The other way, a full libmpv with muxers, means replacing the engine on every platform, a far larger download, and new licence terms.

## Decision

Live MPEG-TS channels play through `ClipRelay` (`lib/core/clip_relay.dart`), a small HTTP server on the device's own loopback. The player opens a short local address that holds a random token and nothing else; the relay asks the provider with the headers the player sent, passes the stream back at the player's pace, and copies it into a `ClipBuffer`: about five and a half minutes on disk in four-second pieces, deleted as they age and when the channel changes. Still one connection to the provider. A clip is the pieces that arrived over the chosen span, ending at what was on screen (the newest bytes, less what mpv holds beyond the playhead), from the first whole transport packet.

HLS channels, movies, catch-up and grid tiles are not relayed. A channel that fails twice through the relay plays directly until the next channel. Settings, Playback has a switch to turn the relay off. Samsung TVs play through AVPlay, so they have none.

Clips are rows in `capture` with `kind = 'clip'`, saved as done, in a Clips folder inside the recordings folder. That adds the column `kind` (default `'recording'`), so the schema goes from version 10 to 11. Every existing row stays a recording.

## Consequences

- Live playback depends on a local server. It was checked end to end with the real libmpv on Windows and a public demo stream served at playback speed: it played through the relay, a clip saved, and the clip opened as video. Real providers are the owner's to check, because Claude never plays them (CLAUDE.md, rule 4).
- A clip's edges are within a piece, about four seconds; it is never shorter than asked.
- About five minutes of the channel sit on disk while it plays, in the system's temporary folder, and go when it stops.
- Nothing leaves the device beyond the provider stream that was already fetched. The relay listens on loopback only.
- Later, the same relay could let Record share the player's connection instead of opening a second one.

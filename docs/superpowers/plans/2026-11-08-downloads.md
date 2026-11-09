# Downloads (approved by the owner 2026-11-08)

Download ready debrid streams of movies and episodes to this PC, and show them cleanly.

## Decisions (owner approved the plan and mockup)

- PC first. TV boxes later (little storage).
- Files under the profile's download folder, default `%USERPROFILE%\Videos\Vesper`, changeable in Settings:
  - `Movies\Title (Year)\Title (Year).ext`
  - `Series\Show (Year)\Season 02\Show - S02E06 - Episode name.ext`
  - Subtitles from addons saved beside the file as `.lang.srt`.
- Only ready http(s) debrid streams (the same rule as previews/Play's ready streams). No torrents.
- No accounts: downloads belong to the profile on this PC (a `me.` person table).
- The stream link holds the debrid key: never stored or logged. To resume after a restart, Vesper asks the addons again and picks the same file (by addon, file name and size), then resumes with an HTTP Range request.
- Where to start one: right-click a stream (Download; for an episode also "Download the rest of the season"), movie page Download button, season download beside seasons, an episode row's download key, player More "Download this" (the playing stream).
- When the person doesn't pick a stream, use the stream Play would pick, capped by the download quality setting.
- Downloads page (sidebar) and a Downloads tab in Library: Downloading (progress, speed, time left, pause, cancel), then Series (wide cards), then Movies (posters). A series opens by season with episode rows (size, quality, watched, play, delete).
- Settings: folder, quality (Best, 1080p, 720p), how many at once (1 to 3), "Delete watched episodes and get the next" (off).
- Resume across restarts, retry on drops, disk space check before starting.
- Downloaded titles play from the file, offline.

## Steps

1. ADR + table + migration (schema 12 -> 13), DATA.md, SECURITY.md lines.
2. Engine in `lib/core/downloads/`: queue, ranged HTTP to `.part`, resume, retry, progress, file naming.
3. Entry points: stream right-click, player More, title page, episode rows.
4. Downloads page + Library tab.
5. Season downloads + Settings.
6. Offline play from the file.
7. Tests, analyze, build, open.

## Status

- [x] 1  - [x] 2  - [x] 3  - [x] 4  - [x] 5  - [x] 6  - [x] 7 (built 2026-11-09; not yet tried by the owner, not saved)

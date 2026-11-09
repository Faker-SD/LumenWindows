# ADR 0019: Downloads of movies and episodes, kept per profile

## Status

Accepted, 2026-11-08, at the owner's request: download series and movies, from a stream's right-click menu, the player's More, and the title page, into a clean Downloads page and a Library tab.

## Context

Movies & Shows plays ready streams from the person's debrid service. The owner wants to keep films and episodes on the PC to watch later, offline, organised by movie and by series and season, as simply as Nuvio and with every ability that is possible.

## Decision

- A new profile table, `me.watch_download`, one row per film or episode: the title's facts for the page (names, pictures, year, season and episode), the file's facts for finding it again (the addon's id, the file's name, its size and quality), where it is saved, how far it got, and its state. It is created with the other Movies & Shows profile tables (`_watchPerson` in `db_later.dart`), `IF NOT EXISTS`, so adding it touches nothing already saved and needs no schema version.
- The stream's link holds the debrid key, so it is never stored or logged (rule 3). A download in progress keeps its link in memory only. To go on after Vesper restarts, it asks the addons again for that film or episode and takes the stream with the same addon, file name and size, then carries on from the bytes already on disk with an HTTP Range request.
- Only ready http(s) streams download, the same rule the preview uses: never a torrent, never one the service would still have to fetch.
- When the person doesn't pick the stream, the Smart pick chooses (`download_pick.dart`, the owner's ask on 2026-11-09): up to 1080p, the leanest proper file of its quality, 720p only when that 1080p is over 4 GB for an episode or 10 GB for a film, never a remux while anything else is ready, and 4K only when it is all there is. Settings can choose Best, 1080p or 720p instead.
- A downloaded file plays with the subtitles saved beside it listed first in the player, so they work with no internet; subtitles inside the file show as always.
- Files go to the profile's download folder, `Videos\Vesper` at first, laid out the way Plex and Jellyfin read it: `Movies\Title (Year)\Title (Year).ext` and `Series\Show (Year)\Season 02\Show - S02E06 - Name.ext`. A download is written to a `.part` file and renamed once whole. Subtitles from the addons are saved beside it.
- Nothing new leaves the device: a download fetches the same file Play would, from the same service.
- PC only for now. A TV box has little storage, so downloads there wait.

## Consequences

A profile's downloads list lives in its own database, so switching profile shows that profile's downloads. Files stay on disk if the database is reset; Delete in Vesper removes the file too. Kids profiles don't download, as they keep no Library either. Picture links that hold an addon's key are not kept, the same as Library (`holdsAddonLink`).

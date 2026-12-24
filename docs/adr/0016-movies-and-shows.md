# ADR 0016: Movies & Shows, through Stremio addons, in a look after Nuvio

## Status

Accepted, 2026-11-04, by the owner. They asked for a films and series section that uses their own debrid service through addons such as AIOStreams, set up with Duck Streams. It should look and behave very much like the open-source Nuvio app.

## Context

Debrid services such as TorBox and Real-Debrid hand back ordinary web links, and Vesper's player already plays those. The common way to reach them is the Stremio addon protocol. It is public and documented, and AIOStreams, Torrentio, Comet, OpenSubtitles and many others speak it. Each addon gives lists of titles, a title's details, the ways to watch it and subtitles.

The owner wants Nuvio's layout and player. Nuvio is GPL-3.0, so copying any of its code, art or icons would force Vesper to become open source. Vesper stays private.

## Decision

- **Its own part of Vesper.** Movies & Shows lives under `/watch`, in its own frame, with its own look in `lib/ui/watch_look.dart`.
  - On a PC, a floating pill at the top. On a TV, a rail on the left.
  - Live TV leads back to the rest of Vesper.
- **Addons belong to a profile.** People add one by pasting its install link (`https://...` or `stremio://...`).
  - The profile's file keeps what the addon offers (its manifest) and a hash of the link, so the same addon is never added twice.
- **Addon links stay secret.** An addon's link can hold the person's debrid key.
  - The link lives only in the OS keystore, as `addon-<profile>-<addon>`.
  - The addon's host is hidden from the log, and failure text never quotes a link. The wording is in `failure.dart`.
- **Replies are kept** in the profile's `addon_cache`, keyed by the request's path, which holds no secret. Pages paint from it at once and refresh in the background. A row or page still shows when the network is down.
- **Every addon is asked at once.** Each list or details request gets 8 seconds and each stream list 15, because stream addons that gather many sources (AIOStreams) can be slow; a slow addon holds up only its own row. A title's details come from the first addon to answer well. Resting the pointer or the remote on Play, an episode or a Continue watching card for 300 ms starts asking for its streams early (at most two at once), and stream replies are kept in memory only, for 10 minutes, never on disk, because their links can hold debrid keys.
- **Kids profiles have no Movies & Shows,** until there are age filters.
- **Every profile starts with two free addons, as Nuvio does** (the owner's call, 2026-11-05):
  - Cinemeta, Stremio's own list of movies and shows, for Home, show pages and search.
  - OpenSubtitles, for subtitles.
  - Neither gives streams, so rule 6 stands: Vesper ships no channels, playlists or stream providers.
  - Each is added once per profile, and one that is removed stays removed. Kids profiles get none.
- **Vesper Catalog, built in, from TMDB** (the owner's call, 2026-11-05), so every profile gets full rows from the first launch.
  - The link `vesper://catalog` is answered on the device by `VesperCatalogClient` in `lib/core/addons/vesper_catalog.dart`, in the addon protocol, so the cache, rows, order and Settings treat it like any addon.
  - It offers trending, popular, top rated, in cinemas, coming soon, airing, one row of films and one of shows per big streaming service where the person lives, anime, documentaries, family, acclaimed and international lists, plus details, seasons and search.
  - Every title carries its IMDb id, so stream addons find it. TMDB's id for each is asked once and kept in `tmdb_imdb`.
  - It uses a TMDB key built into Vesper at build time, else the person's own. With neither it is not offered.
  - With a key it is the first starter, put first in the list, and new profiles no longer get Cinemeta. A profile that has Cinemeta keeps it.
  - A title page takes the details of the first addon in the person's order if it answers within 1.5 seconds, so these richer details lead; after that, the first good answer wins.
  - TMDB's credit line shows in Movies & Shows Settings, Addons, and in Vesper's About.
- **Skip intro, recap and credits on nearly every episode** (the owner's call, 2026-11-05). The player trusts, in order:
  - The file's own chapter names.
  - IntroDB (`api.introdb.app/segments`), a free shared list of skip times that needs no key. It is asked once per episode or film as it starts, with only the IMDb id and, for an episode, its season and number, and gets 4 seconds. Answers are kept in memory for the run. Its credits are offered only when they end more than 20 seconds before the file does, since Up next handles the end. Code: `lib/core/addons/skip_times.dart`.
  - An intro learned from the person's own jumps: forward by 30 seconds to 3 minutes, in the first 6 minutes of an episode, by one timeline click or several presses a moment apart. It is kept per show in the profile's `person_pref`, and offered from 2 seconds before its start, only when neither the chapters nor IntroDB know the intro. Pressing Skip is never learning. Code: `lib/core/addons/skip_learn.dart`.
  - TheIntroDB (theintrodb.org) was looked at as a second source, but its API docs could not be confirmed, so it is not used.
- **A hover card with a muted preview, as Netflix does** (the owner's call, 2026-11-05, from a mockup). On Home, Search and See all on a PC, a poster the pointer rests on for 0.15 s grows into a card (half a second until 2026-11-06, when the owner asked for it almost at once; a profile that saved a time in Settings, Look keeps it): the wide picture and logo, Play (Resume, or the episode it starts), Save to Library and More info, then the IMDb score, year, age rating, seasons or running time, genres and a short story.
  - As soon as the picture moves, a muted preview of the title itself fades in over the picture: a film from 30% of the way in, a series from the episode Play would start, 40% of the way in, so it lands in the story clear of intros, opening songs and end credits (fixed times, 10 and 3.5 minutes, until 2026-11-09). It plays about 30 seconds, then the picture comes back. A round key unmutes, and stays so until Vesper closes.
  - It plays only a ready debrid stream, ranked as `bestStream` ranks them for Play but 1080p before 4K and the lighter file first (`previewStream`), never a torrent or a stream the service would still fetch, and keeps the picture with nothing said when none is ready within 5 seconds. Its audio is the language the full player would choose: the show's own choice, else the Playback page's, else the device's.
  - Speed (2026-11-06): the streams, and for a series the details that say which episode, are asked the moment the pointer lands on the poster, before the card opens. The preview starts 0.3 s after the first addon names a ready stream, without waiting for slower addons. The card's facts still say the quality Play would start. The link goes to mpv in memory, as the main player's does, and is never logged.
  - One preview player serves the whole app, small buffer, no subtitles. It stops the moment the card closes, the page changes or the full player opens, and is let go when Movies & Shows closes. A box that holds one decoder (Budget), or less motion asked for, keeps the picture only.
  - On a TV there is no card: the banner shows the same facts and plays the same preview once focus rests about a second.
  - Code: `lib/core/addons/watch_preview.dart`, `lib/screens/watch/watch_preview.dart`, `watch_hover.dart`, `watch_hover_card.dart`. SECURITY.md lists the stream it opens.
- **Pop out, as Nuvio's picture in picture** (the owner's call, 2026-11-05). On a PC, the player's Pop out key (beside Full screen) and P carry the film or episode into Vesper's own pop-out window, the one the live player uses (`PopOutLayer` in `screens/popout.dart`), so the person can browse while it plays.
  - The playback itself moves over, so nothing reopens: the same place, audio and subtitle tracks, volume and More settings. Back to full player hands it back the same way. Leaving it goes out of full screen.
  - Hovering shows the title, mute, Back to full player and Close along the top, back 10, play and forward 10 in the middle, and a thin timeline. The scroll wheel sets the volume. It drags, resizes from its corner, keeps 16:9 and remembers its place and size, as the live one does.
  - It keeps the place every 10 seconds, on pause and on Close. At the end of an episode it plays the next one on the same source (`pickNext`), as Up next does. With no stream on that source, at a film's end, or after three episodes with nothing pressed, it stops there and keeps the place.
  - Opening another title, or a live channel, replaces it. Back and Esc in the player still close it, as before.
  - It floats over every Vesper screen, inside Vesper's own window, so it does not stay over other apps as Nuvio's does. On a Windows PC that changed on 2026-11-06: the pop-out is its own window over every app, a second Vesper ([ADR 0017](0017-popout-window.md)). What is written here still holds for other devices.
  - Opening a live channel no longer closes the Windows pop-out window (ADR 0017).
  - `popOut.active` is true while anything plays in the pop-out, and previews check it. A Movies & Shows title there does not set `popOut.busy`, which is about a live account's single connection.
  - Code: `lib/screens/watch/watch_player_popout.dart`.
- **Play goes straight to the best ready stream** (2026-11-05, the owner's ask). Play on a title, an episode card, Continue watching, Shuffle and the player's Episodes panel open `/watch/go`, which shows the title's wide picture and logo while the streams arrive, waits 1.5 s after the first ready stream so a better one can still win, then hands over to the player in the same frame. With nothing ready it opens the streams page to pick. The Autoplay setting now defaults to Best ready stream; "Off, I pick" brings back the streams page. "Choose a source" (episode and Continue watching menus, and a key beside Play) opens the streams page with no countdown. The player keeps its volume from one episode to the next. Code: `lib/screens/watch/watch_go.dart`, `watch_loading.dart`.
- **No Nuvio code, art or icons.** Its layout, sizes, colors and behavior are written up in `docs/movies/` in our own words.

## Consequences

- **No new package, and the schema version stays 11.** Two new tables, `addon` and `addon_cache`, join `personTables`. They are created when a profile file is opened.
- **Each addon the user adds is contacted directly.** It sees the internet address and what was asked for. SECURITY.md says so.
- **Backups don't carry addons yet.** Their links can't leave the keystore anyway. On another device, the person pastes them again.
- **Later phases are planned in `docs/movies/design.md`:** streams and the player, then series flow, then IPTV inside, then extras.
- **An episode or film counts as watched once Up next would show:** in its end credits, or past 92%. Moving on during the credits marks it, so the show's page and the player's Episodes list put a check on it.
- **A recent film says In cinemas or Coming to cinemas, and when it is expected on streaming**, from TMDB's release dates for where the person lives, through Vesper Catalog, kept in memory only. Its poster in rows, grids and search carries the same tag. A film 150 days past its cinema date with no streaming date known is taken to be out.
- **A title's page shows six trailers at most:** full trailers first, then up to two teasers.
- **Anime episodes carry a Filler or Part filler tag from Anime Filler List**, the list fans keep (the owner's choice, 2026-11-06). It has no feed for apps, so Vesper reads its pages, once a run, in memory. Episodes are lined up by their place across the seasons, and each one is tagged only when its own air date agrees with the list's, or by its air date alone; a show that does not line up gets no tags. If the site changes its layout, the tags quietly stop until `core/addons/watch_filler.dart` is updated.
- **Vesper Catalog numbers anime seasons the way Cinemeta does** (the owner's request, 2026-11-06), because TMDB often lumps them into one long season and streams, skip times and subtitles look episodes up by the usual numbers. For a Japanese animation series it asks Cinemeta for the same IMDb id and takes its season and episode split, keeping TMDB's titles, words and pictures for each episode whose air date agrees within 2 days at the same place across the seasons. If Cinemeta fails or has no episodes, TMDB's numbers stay. Season posters are dropped for a season cut from a lumped one. Progress saved under the old lumped numbers does not carry over (`core/addons/vesper_catalog_anime.dart`).
- **One rule says whether an episode is out** (`isOut` in `core/addons/watch_next.dart`): a dated one from 20:00 UTC on its air day (Tier 2, `airDayFrom`), an undated one only when a later episode is out. Play, Up next, Shuffle and Continue watching follow it, and an episode card not out yet says "Coming" with its date.
- **Paused, a tall panel at the left lists who is in it**, as Prime Video does, and clicking anyone there or in a title's Cast row searches their name on Google in the browser.
- **Progress is never plain white:** the timeline, its dot and the partly-watched bars use the profile's Look color, or Vesper's own Appearance color while Look is left on White (`progressTint` in `ui/watch_look.dart`). The pop-out window is told the color with the stream.
- **Anime episode names are Cinemeta's** (owner, 2026-12-23: Yu Yu Hakusho's names differed from the phone's): Vesper Catalog keeps TMDB's pictures and words where the air dates pair, under Cinemeta's name, also when TMDB already splits the seasons as Cinemeta does (`withCinemetaNames` in `core/addons/vesper_catalog_anime.dart`).

# Backlog

Work that is known but not scheduled. Items leave this file when they ship, and [PROGRESS.md](PROGRESS.md) keeps the record. Other players are a reference for what users can do, not how it should look. Vesper keeps its own design.

## Next

- Confirm the buffering fix on a real stream. The log now says whether delivery kept up.
- Tune the brain's scores on the real account.
- Guide coverage: the provider's own guide has listings for only about 3,350 channels, so even perfect matching tops out near there. After Match all, about 10,800 of 35,800 channels that want a guide have one. A fuller guide source would do more than any matching, and adding one is the owner's call: it is a new place Vesper reads from.
- Guide: near the end of a day, with the grid scrolled as far as it goes, an empty row's "Fix match" note sits off the right edge. Seen at 23:46 in `channel_screens_test` "an empty row offers a fix", which fails then on the old code too.
- Refresh rewrites every row even when nothing changed, which costs about 3 seconds on a big account. Skip unchanged rows.

## Sooner or later

- Sports: favorite a league, not only a sport or team
- Home: category filters on On now, and "3 versions" labels on rows
- Placeholder channels: about 5,900 "NO EVENT STREAMING" and 800 "ENDED" rows sit in the main list. They go last in search, but could be folded away
- Search: groups as their own results section
- Reword failures outside sources and playback: TMDB, recordings and backup
- Live preview: the old preview can still be closing when the next one opens, which an account limited to one stream could refuse
- Very large movie libraries: a first keystroke on a short word takes up to 300 ms
- Stage 3: check on a real box, above all a picture on Android, the remote's mic and speed. Emulators are done, see [TV.md](TV.md)
- Movies & Shows pop-out window (ADR 0017): check a saved place still lies on a screen that is plugged in; carry an addon's subtitle file on to the next episode; try the same window on the Mac

## Smoothness still to do

- Guide and Live still take about 140 to 215 ms to open in the debug runtime. Measure the release build, then split what remains.
- The first visit to Movies counts titles on the UI isolate, about 130 ms on a big library. Warm it off the UI isolate after an import.
- Fullscreen itself is Windows resizing the window, which Vesper cannot shorten. Check how it feels now the page is lighter.

## Code health

Files past the 500 line convention. Split one when next working in it:

`screens/player.dart` 1024, `screens/sports.dart` 760, `ui/look.dart` 742, `core/importer.dart` 730, `screens/guide.dart` 663, `screens/multiview.dart` 649, `core/store.dart` 621, `ui/tv.dart` 618, `core/engine.dart` 605, `ui/art.dart` 597, and six more just over the line.

Several Guide and TV tests fail late in the evening, from about 10:30 PM until past midnight, on the saved code too: their listings run past midnight, where the Guide's day ends. The TV test of leaving the loading page fails then as well. They need a clock tests can set. `nowS()` is one place, but 63 other spots read `DateTime.now()` directly. Found 2026-11-04.

Downloads (ADR 0019), later: on TV boxes, which have little storage; a download key on each episode row (today it is in the row's right-click menu and the season key); sorting the Downloads page. Found 2026-11-08.


## Needs an owner decision

See the open topics in [PLAN.md](PLAN.md).

Movies & Shows, owner direction 2026-11-05:

- **Accounts later.** Everything a person builds up (addons, progress, Library, watched marks, picks, look) lives in the `me.` person tables keyed by profile, so an account can later own and sync them. Never store it in a way only one device can read. Addon links and keys stay in the keystore even then.
- **Selling Vesper later.** TMDB's free key is for personal use; a paid Vesper needs TMDB's commercial license, or a catalog of our own. Scraping TMDB breaks its terms, so an own catalog would be built from open data (Wikidata is free for any use) plus licensed pictures, with TMDB as one feed. Keep the catalog behind `VesperCatalogClient` so its source can be swapped.
- **Disk space.** Movies & Shows must not grow Vesper much: caches have a size cap and are pruned.

## Won't do

Premium tiers, source caps, Multi time limits, telemetry, VPN settings or recommendations.

## Vesper should beat every other player on

- Explaining why a channel was chosen and how sure it is
- Showing match confidence, with a fix on any "no guide" row
- Learning from the user's own picks on renamed event channels
- Warning before exceeding the provider's stream limit
- Speed: importing a huge account, and every keystroke of search
- Saying the specific reason whenever something fails
- Sending almost nothing off the device, and showing that plainly

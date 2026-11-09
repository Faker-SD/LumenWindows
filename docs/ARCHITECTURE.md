# Architecture

```
Screens (lib/screens)      what you see
   |
Store (lib/core/store.dart)    all data access and app state
   |            |              |
Brain        Importer       Engine
(core/brain) (isolate)      (media_kit / libmpv)
   \            |
    SQLite + FTS5 (core/db.dart)
```

## Import

`runImport` runs on its own isolate, which is the one writer for lists. For Xtream, channels, movies, series and the guide start together. Each list is fetched and read on its own isolate, with title reading spread across cores, and arrives without being copied. Rows carry their adult and no-guide marks as they are written, and each list commits in one transaction, so channels are usable while the rest arrive. The guide runs on its own isolate with its own connection, reading through the hand-written parser in `sources/xmltv_parser.dart` and writing 25,000 rows at a time in short transactions. A part that fails goes again alone once the others finish, and if it fails again the rest still lands. Xtream passwords and portal MAC addresses reach the isolates only as an argument. See [ADR 0008](adr/0008-parallel-import.md).

`finishGuides` ends every run: it links channels, clears old listings, and rebuilds guide times and match hints. A scheduled refresh waits while a full player is open.

## Search

The screen waits for a pause in typing. Channels, movies and series come from the `find` index, on `title` and `name`, and every word may be the start of a longer one. `searchTerms` also tries a number stuck to the word before it, so `fox 5` finds `FOX5`, and one word of three letters or more matches inside a channel name through the `item_feed` index. Channels sort by starred, watched, then how directly the name says it, with event feeds last. `searchGroups` gives the count and the groups to narrow by. Games and programmes come from `Scout.ask`, which reads the whole schedule, so `askAway` runs it on its own isolate. Group names are not searched.

## Sources

`source.type` is one of `xtream`, `m3u`, `file`, `portal` or `tuner`. Everything about adding one lives in `lib/screens/add_source.dart`, which shows one method at a time, and every method runs its check before anything is saved.

- **Xtream** signs in with a server, username and password. The password stays in the keystore, and stream links are built at play time.
- **M3U and file** keep the link or path as typed. A link holding a login is split into an Xtream account instead.
- **Portal** (`sources/portal_client.dart`) is the Stalker protocol: a handshake for a token, then `get_profile`, the itv genres and channels, and `create_link` at play time. The MAC address is a password: it stays in the keystore and travels only in the Cookie header, never a URL. A channel's command is stored only when it can hold no token. Other commands are read again into memory when played. Live channels only.
- **Tuner** (`sources/tuner_client.dart`) reads `discover.json` and `lineup.json` from the address typed. The network is never searched.

See [ADR 0006](adr/0006-more-sources.md). The portal and tuner code has only met fake servers written for its tests.

A failure that means nothing answered, at an address that looks private (`sources/private_address.dart`), says to connect to that network first. It changes wording only, because a private address that answers just works. Vesper has no VPN settings.

## The brain

Answering "warriors" takes four steps, each testable alone:

1. **Understand** (`brain/teams.dart`, `brain/intent.dart`): turn text into teams, using names, nicknames, abbreviations, cities and fuzzy spelling. Ambiguous names like "giants" keep every candidate, and games today break the tie.
2. **Locate the game** (`game` table): find the live or next game from schedule data. Names on the schedule are searched directly, so a player or tournament needs no dictionary entry, and they correct spelling too. A sport or league name lists what is on.
3. **Find feeds** (`brain/finder.dart`): combine three kinds of evidence, then merge per channel:
   - **Event name:** the channel name mentions the teams.
   - **Guide:** a listing during the game names the teams.
   - **Broadcast:** the game's network matches a channel, through `brain/networks.dart`.
   - **Event:** a channel or listing names the tournament or race.
   - **Sport:** the guide shows the sport at that time, or a channel is named for it. This is the weakest evidence and says so.
4. **Rank** (`brain/scores.dart`): evidence strength, then quality, what you have watched, and your corrections. Each result keeps its reason, so the UI can explain it.

## Sports data

`game` holds three kinds of row: `team`, `duel` (tennis and fights) and `field` (golf and racing). `brain/scoreboard.dart` turns any feed reply into these rows. Sports the feed lacks are found through channel names and guide listings only. See [ADR 0003](adr/0003-every-sport.md).

## Guide linking

`brain/linker.dart` runs after each guide import and links unmatched channels in order: exact guide id, normalized guide id, exact name, name without country prefix, then the best name in the guide's index. Each link records how it was made in `item.guide_how`, so weak matches can be reviewed. A link set by hand in review is `manual` and survives refreshes. A sure name match, and anything accepted in bulk or by Match all, is `auto`: kept, but judged again on the next import. Earlier `token` guesses are judged again too, and dropped when no name fits.

How sure a name match is comes from `brain/guide_match.dart`. Shared words are not enough, because one guide often carries the same name in several countries and names that differ only by a number. So a different country, or a different channel number, caps the score, and only the same name in a country both sides agree on links without asking. Guide ids that carry more than 40 names, and ids with no listings, are left out of name matching.

### Built on one account, meant for any

The rules were tuned against one large real account, so each one is written to hold for providers that look nothing like it:

- **Country** is read from a tag at the start of the group, then of the channel name, however the provider writes it: `US|`, `US:`, `[US]`, `(US)`, `USA -`, `US ▎`. A provider that never tags a country keeps plain name matching, and a region tag such as `LATAM|` counts as "somewhere", never as a country.
- **Codes** are only ever compared with each other. `AR` is Arabic on some accounts and Argentina on others, and that changes nothing.
- **Package words** in guide names (`m`, `vo`, `now`, `wow`) imply a country only where the package exists in one country.
- **Crowded ids**, a sport filed under the wrong group (an NFL game under `SOCCER PPV`), sponsor names on events and `+` channels (ESPN+ is not ESPN) are handled as general rules, not as names from that account.

New rules need a test with at least two ways of writing the same thing, in `test/match_accuracy_test.dart`.

A source can carry any number of guides in `source_guide`, next to the one it names itself. Links holding a login are refused, and the guide a provider names is never stored, because its link can hold the password. `refreshGuide` reloads guides alone on `source.guide_hours`, apart from channels.

Listings belong to a guide id, not a source, so one source's guide time goes through `guide_offset`: the shift of each guide id its channels use, read by the shifted `listing` view and by `channelSql`. Nothing stored is rewritten. Two sources sharing a guide id share its times.

## Match review

A suggestion is a fuzzy search of the guide, too slow to run per row on 60,000 channels. So the import works out the best one for each channel in `guide_hint`, and `item.no_guide` marks events, 24/7 and radio. Tabs, counts and accepting in bulk are then SQL in `data/guide_review.dart`, read off the UI isolate. Counts take about 190 ms at 60,000 channels, which is why they don't run on it.

## Learning

`feed_vote` stores choices per team: picking a feed adds weight and marking one wrong removes it. It stays on the device.

## Profiles

Favourites, watch history, resume points, followed teams, feed corrections and My groups live in one file per profile, attached as `me`, so unqualified table names reach whoever is open. Everything else is shared. Those tables must never exist in the main file, and anything that must hold for everyone goes through `eachProfile`. A Kids profile filters through `kidsSafe` in `lib/core/kids.dart`, which `liveVisible` and the media filters are built from. See [ADR 0004](adr/0004-profiles.md).

## Channels you arrange

A refresh rewrites a channel's provider fields, so everything the user sets sits in columns the importer's upsert never names: `custom_name`, `custom_number`, `place`, `shift_s`, `hidden`, and `category.my_pos` for group order. Lists sort on `chanPlace`, which is `place`, else the user's number, else the provider's, inside each source. `item_place` indexes exactly that expression. A move writes one row: `place` becomes a value between the two neighbours, so a list of 60,000 costs the same as a list of ten, and when a gap runs out of bits only the channels sharing that whole number are spaced out again. A moved channel keeps its number, so typing still reaches it and Up and Down follow the order on screen. A number you set wins over a provider's in any source, and a clash inside a source swaps the two numbers so nothing is left unreachable. A My group has its own `pos`, so arranging one leaves the main lists alone. See `lib/core/data/channel_edit_data.dart` and `my_group_data.dart`.

## For You

A built-in group of the person's own local stations, regional sports channels and national channels, ranked by where they live (ADR 0013). `brain/recognize.dart` reads each channel's name against Vesper's own lists of cities (`brain/places.dart`) and stations (`brain/stations.dart`, whose table is split across `station_list_a.dart` and `station_list_b.dart`), and after every import `markStations` stores the result in `station_mark` on an isolate. `data/for_you_data.dart` makes each person's list from those marks and writes it into My group `-1`, so paging, moving and Ch + and - are the My group code. Guesses sit in `for_you_part` with `sure = 0` and show only under Maybe for you. `screens/for_you_list.dart` adds the section headings in Live, `for_you_setup.dart` is the three-step setup, `for_you_settings.dart` the Settings section. A Kids profile has none.

## Guide kinds and catch-up

`guide_kind.dart` reduces a guide's category to a short kind when the guide is imported, and only that is stored. One channel's guide time is `item.shift_s`, added on top of the whole guide's in `channelSql` and passed to `listings` and `programme`, so channels sharing a guide id can differ. The brain still reads the whole-guide time only, because adding a per-row shift would cost `listing_end` its index. Catch-up is Xtream only: the importer stores `tv_archive_duration` and the provider's clock offset, and `Store.playCatchup` builds the timeshift URL when something plays. It is held in memory like every other stream URL.

## Title details

With the owner's own key, `sources/tmdb.dart` looks up one title when its page opens and caches the answer in `title_info` for 30 days. Only the title and year are sent. More like this keeps only titles found in the library, by normalized title. With no key nothing is sent and the page is unchanged.

## One poster per title

Copies of a movie or series share `item.title_key`, `base|year`. `sources/titles.dart` reads each provider line at import, on the isolate, and `settleTitles` in `library.dart` then places copies with no year across every source: with the only year their name has, otherwise alone. `item.title` is the cleaned name and `item.name` the provider's line, so search and the adult word list still see all of it.

Nothing about a group is stored. Lists ask for the first copy of each title by the sort column (`firstCopy`), through `mediaShownAs`, the filter every list uses, so hidden groups and Kids apply at once. `lib/core/data/version_data.dart` holds what follows a title between copies: `kin` finds them, for an episode by season and number too, and resume, Saved and fetched details read through it. A title opens on the version played last, then the best the screen shows (`rankVersions`). See [ADR 0007](adr/0007-title-grouping.md).

## Movies & Shows

Movies & Shows lives under `/watch` in its own frame (`screens/watch/watch_shell.dart`) and its own look (`ui/watch_look.dart`), after Nuvio's layout but with none of its code (ADR 0016). `core/addons/stremio.dart` reads the Stremio addon protocol, `addon_client.dart` asks one addon with an 8 second limit, and `watch_rows.dart` asks every addon at once for Home rows, a title's details (first good answer wins) and search. `data/addon_data.dart` keeps each profile's addons in its own file: the manifest and a hash of the link, with the link itself in the keystore. Replies are kept in `addon_cache` by request path, so pages paint at once and refresh behind. Kids profiles have no Movies & Shows. Its own app tile sits under the Vesper logo on a PC and beside it on a TV (`watch_app_tile.dart`). Its Settings hold the profile's own look (`data/watch_look_data.dart`), its addons and autoplay. Streams come from every addon at once into memory only (`addons/watch_streams.dart`), are ranked by `addons/streams.dart`, and play in its own player (`screens/watch/watch_player*.dart`) on the usual engine. Where someone stopped is kept per profile in `watch_progress`, with the stream chosen remembered by name and release group, never its link. Open on can be Movies & Shows, and its default is Last screen, so a TV comes back to the title it was on. The plan for later phases is `docs/movies/design.md`.

## Playback

`Engine` wraps one libmpv player. URLs load through libmpv's `loadfile` command, because `player.open()` writes them to a temp file and an Xtream URL holds the password. Live streams reopen after a stall, then switch feed, then explain the likely cause. HLS master playlists are read first so a single variant can open directly, which avoids a slow start. Live rewind uses libmpv's in-memory back buffer. Previews on Live and Guide let go of their connection before the full player opens, because many accounts allow one stream.

A live stream arrives only as fast as it plays, so its buffer never grows on its own. It holds `liveCushionS` seconds before playing, and each gap doubles the hold, up to 8. Dropped connections resume through FFmpeg's reconnect options. Each gap is logged with arrival and video rates. The controls over a film are `PlayerDock`.

## Recording

The libmpv build has no muxers, so `stream-record` turns itself off. `lib/core/recorder.dart` saves the provider's bytes directly instead: plain streams are copied, and HLS is followed segment by segment. It needs no decoder and works on every platform. Scheduled recording runs through `lib/core/data/capture_data.dart` while the app is open. Recording from the player opens a second connection, so an account limited to one stream reports that it can't record what is playing. Encrypted HLS can't be saved this way and fails with a clear state.

## Settings below the Store

Code with no Store to ask, like the source clients, the recorder and the engine, reads `core/knobs.dart`. `syncKnobs` in `data/look_data.dart` keeps it in step, on the same path as the Guide time. The import isolate gets the user agent in its `ImportJob`, because it cannot see the app's copy.

## Delay scores

Everything that shows a score reads `game`, so Delay scores holds back the write and not the read. `_storeGames` lets a game that has not started through at once, queues the rest in `HeldBack`, and a 5 second timer releases them, which also delays the alerts raised in `noticeGames`. A game page's detail comes straight from the feed, so `MatchStore` holds that back the same way.

## Multi and stream limits

An account's limit is `source.stream_limit`, from `max_connections` in the login reply or a tuner's tuner count. A refresh fills it in when it is empty, and never replaces one set by hand on the source page. Many providers report fewer streams than they allow, so Multi is tried, not refused, and it learns from what works (`data/multi_try_data.dart`). When tiles of one source keep a moving picture together for 6 seconds, the pref `multi.worked.<id>` keeps the most, and `Store.multiLimit` uses it in place of a lower reported number, for Multi, the player's neighbour warming and the feed check. A number typed on the source page sets `multi.byhand.<id>` and always wins. An unknown limit stays unknown, because what worked is a floor. `Store.multiRoom` adds up the sources that hold channels: one stream in all invites a second channel, more shows the number, and a source that says nothing leaves it unknown. Local files have no limit and aren't counted. Adding a tile past the limit still asks first, worded as a try when the limit is one or was learned here. A tile that gives up while another from its source plays on says the limit is the likely cause (`tileLimitText`) and offers to remove it; `screens/multi_try.dart` watches for both. A Samsung TV plays one tile, so it has nothing to try. Both prefs go when the source is removed.

## Staying smooth

A frame has 16 ms, and SQL runs on the UI isolate, so two habits keep it there. Pick ids first, then read full rows with `channelRows`, because `channelSql` is quick for a page and slow to sift through every channel. Name the join order with `CROSS JOIN` when a small personal table should lead, or the planner can scan `item`. Counts are not cached: a stale one can show a group that should be hidden, including from a Kids profile.

`_nudge` is for when only time passed or a score moved. It is skipped while `playerOnTop` is set, because a rebuild under the full player holds up the video's frames. The player calls `caughtUp` when it closes. Anything that reads every programme or channel name runs away from the click: `askAway` for search and `sportGuideAway` for the Sports page, which shows its games first. The theme is rebuilt only when the look changes. The player opens with no route animation. The side panel has no live blur, since only the window's backdrop sits behind it. `Wash` keeps its blur in its own layer. `test/bench/screens_bench.dart` times every screen.

## Keys

`data/key_data.dart` holds every command, its scope and its first keys. `KeyMap` lays the saved keys over those, and `ui/controls.dart` turns them into shortcuts for a screen. `screens/app_keys.dart` handles the Anywhere scope in a late key handler, so anything focused answers first. The test in settings_data_test.dart holds `shortcutGroups` to the code, and settings_prefs_test.dart holds it to `Cmd`.

## Logs

`core/log.dart` writes `logs/vesper.log` and rolls it at 1 MB, keeping three old files. Every line goes through `redact`, which also takes out the hosts, usernames and passwords the Store tells it about, and a report redacts again as it reads. Nothing here is sent anywhere.

## Look

`lib/ui/look.dart` holds every token. `Glass0` is frosted glass with a lit rim, kept to things floating over content (sidebar, player controls and panels, the Sports header, keys on artwork), because each one samples what is behind it. Motion goes through `ease`, `quick`, `glide` and `motion()`, which honors the system's reduced-motion setting. The accent is a preset name or any `#RRGGBB`, read by `accentFrom()`. A theme is a `Tone`, reached through `context.tone`. Surfaces and text are white over the backdrop, so a Tone only sets the backdrop, solids and glass, and `Ink0` stays const. `ui/scale.dart` draws the whole app on a smaller or larger canvas for Interface size. A light theme would need `Ink0` to change, and every screen checked by eye.

## TV

`isTv` in `core/device.dart` is true on Android, and on Windows with VESPER_TV=1. A TV draws the same screens on one fixed canvas, 675 units tall, so nothing is laid out twice. `ui/tv.dart` holds the canvas, Back, long press and focus, and `screens/tv_shell.dart` the rail. `Budget` in `core/device.dart` is the one place for what a low-end box can afford. See [TV.md](TV.md).

## Pop-out

`lib/screens/popout.dart` holds the one stream playing outside the full player. The player hands over its running Engine rather than reopening, so returning to full size does not restart the stream. Previews check `popOut.busy` first, because many accounts allow one connection. Live and Guide offer "Preview here too", which sets `previewsToo` until the next pop-out, and those previews always start muted. The window lives above the navigator, in `MaterialApp.router`'s builder.

On a Windows PC, Movies & Shows pops out into its own window instead: a second Vesper, started with `--popout`, that opens no database and only plays (`screens/watch/watch_popout_window.dart`). The two talk over the window's stdin and stdout, one JSON message per line (`core/popout_wire.dart`, `core/popout_open.dart`), and only the open message carries the stream's link. The main Vesper keeps Continue watching, the next episode and the window's place (`screens/watch/watch_player_window.dart`), and tells the window to go quiet when `soundStarts` in `core/playback.dart` says live TV started making sound. `popOutAsWindow` is the one place that picks this or the small window inside Vesper. See ADR 0017.

## Phone pairing

`lib/core/pair.dart` lets a phone send an account to the app with no outside service. While `lib/screens/pair_screen.dart` is open, `PairServer` listens on the private IPv4 address of this device, on a random port, for at most 10 minutes. The QR code holds `http://<ip>:<port>/<token>#<key>`. The page is plain http, so it can't use `crypto.subtle`, and the browser never sends what follows the #. The page encrypts the form itself with ChaCha20 and signs it with HMAC-SHA256 (subkeys from that key, encrypt then MAC). `openPairMessage` is the Dart side, and a test runs the page's own JavaScript in node to keep the two in step. Only private-range clients get an answer, a form is accepted once, and 5 bad posts end the session. What arrives is a `PairForm` shown as server and username, and nothing is checked or saved until the user presses Add, which runs `checkGuess` and `addChecked` as the typed form does. This protects against anyone listening on the Wi-Fi. It does not stop someone able to tamper with traffic there, who could swap the page itself, because a local page has no certificate. The phone's page and its script live in `lib/core/pair_page.dart`. If no phone has opened the page after 30 seconds (`pairHintAfter`), the screen says what usually blocks it: mobile data, a guest network, or Windows' firewall. Windows asks once whether to allow Vesper, and home Wi-Fi is often marked Public, so the screen asks for both boxes to be ticked. In TV mode on a PC the screen leaves full screen while it is open, so that question can't hide behind it.

## Match centre

`brain/match_parse.dart` reads per-game detail, `data/match_data.dart` fetches and caches it one game at a time, and `MatchData.shown()` is the only route to the screen, so Hide scores holds for every section.


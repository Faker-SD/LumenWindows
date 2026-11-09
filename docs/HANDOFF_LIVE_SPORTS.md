# Handoff: Live TV and Sports

A running record of the work on Live TV and Sports, kept apart from Movies and
Series so this part can be handed over on its own. Newest first. Each entry
says what changed, where, and what is still unchecked on a real playlist.

Rules that hold here as everywhere: no provider hostname or login in code,
docs or commits; files over 500 lines must not grow; ask before adding a
dependency; anything new that leaves the device goes in docs/SECURITY.md.

## Where things stand (2026-11-07)

Read this first. The dated log below keeps every step, including some that
were later undone; this section is what is true now.

### Live TV sidebar (`lib/screens/live_side.dart`)
- **Groups fold** under a country (flag and upper-case name), under 24/7, under RELAX, or under a provider tag shared by two or more groups (BEE). The rules are `foldGroups`, `foldOf` and `countryOf` in `lib/core/data/explore_data.dart`; the country list is in `lib/core/data/countries_data.dart`.
- **Which folds are open** is kept while the app runs only; every fold starts closed after a restart.
- **A press on a country** lights it and lists every channel of its groups (`ChannelView(where: foldWhere(...))`). A second press while it is lit and open closes it.
- **Dragging in the list understands folds** (`_moveGroup`). A group inside a country moves only within it; Country… moves it elsewhere.
- **Right-click a group → Country…** picks its country by hand (`lib/screens/live_group_country.dart`, pref `live.group_country`).
- **Arrange groups** (`lib/screens/live_arrange.dart`) offers drag, an eye to hide (with Undo), right-click "Move to the top/bottom", and a foldable "Hidden groups" list with an eye to bring each back.

### Channel list (`lib/screens/live.dart`, `live_tile.dart`)
- **Flags:** each channel row carries its country's flag on the logo (`FlagLogo`, `lib/screens/flag_logo.dart`), as do the game page feeds.
- **Marking channels** such as `###### UK ######` split a group, a country's list or All channels into parts that fold, with flags (`lib/core/data/live_sections_data.dart`, `markRowsOn` in `channel_data.dart`). Folded parts are kept in pref `live.parts_shut`.
- **All channels follows the sidebar's order** of groups (`rankGroups`, table `group_rank`).
- **Two filters:** "Filter this list" and "Filter all channels". From 3 letters, both also match the programme on now in the guide.
- **Auto-skip** to the next channel keeps the list still. A click on Loading or Not playing holds it (`skipHeld`, `preview_watch.dart`).

### Home (`lib/screens/home.dart`)
- **Continue watching and On now tiles:**
  - a tile whose channel name gives a game shows the teams' crests (`ChannelArt`, `channel_game_data.dart`);
  - otherwise it shows the guide's programme picture (`listing.icon`), else the logo.
- **Finished games leave Continue watching.** Right-click a tile removes it, with Undo (`continue_menu.dart`).

### Sports and the game page
- **Cards:** every card has a picture band. Teams and duels are split on colours with crests or flags; races and rounds get `_event` (`game_card.dart`).
- **Live now** follows your sports' order, then each sport's league order (`inSportOrder`).
- **Game page side lists:**
  - **Also on now:** the same sport, its competition first.
  - **More <sport> on now:** the rest of that sport.
  - **Other sports on now:** everything else.
- **Other feeds:**
  - up to 20;
  - draggable, with the order kept per competition;
  - guides naming the competition count (`league_names.dart`).
- **Find another channel** searches as Live's filter does, 8 results at a time in its own scroll box.
- **The game preview** keeps playing when the page scrolls. It has a reload key, and takes back the pop-out playing that game.

### The player
`lib/core/engine.dart` is exactly as it was on the morning of 2026-11-07, when the owner watched without freezes: stall after 12 seconds still, next feed after 9 seconds without a start, a frozen-picture check by `video-pts`. The rule below says not to touch it.

### Tests for this area
- `test/explore_test.dart`
- `test/live_sections_test.dart`
- `test/group_rank_test.dart`
- `test/arrange_groups_test.dart`
- `test/stream_badges_test.dart` (Movies, untouched)

## 2026-11-09 (settings moved, black): film settings live in Movies & Shows only

- **Vesper's Settings no longer lists Movie details (the TMDB key) or Movies and Series** (`settings_sections.dart`). The TMDB key is now under Movies & Shows › Settings › Addons. Movies and Series is there under More.
- **Pure black is on by default** in Movies & Shows (`addonBlack`, pref `addons.black`), so the mode opens on a black background as in the cousin's.

## 2026-11-09 (later): Movies & Shows as in the cousin's screenshots

- **Gold tile** at the top of the side menu (`MoviesShowsTile`, `lib/screens/addon_mode.dart`). In Vesper it opens Movies & Shows; inside, it heads that menu. The Movies & Shows group left `appNav`.
- **Movies & Shows' own look,** inside that mode only: its accent (`addonAccent`, pref `addons.accent`) and Pure black (`addonBlack`). Applied by `addonLook` and `addonBackdrop` in the Shell. The Home banner can now be Off (`heroMode`, pref `addons.hero_off`).
- **Settings** (`lib/screens/addon_settings_page.dart`): tabs on the left.
  - Look: Accent, Pure black, Home banner, Poster size, Names under posters, Info card on hover, Corners, and Home rows, which opens the Customize panel. A live preview sits on wide windows.
  - Addons: addons and Trakt/MDBList.
  - Playback: streams and player.
  - Downloads: folder.
  - More: the full Movies and Series hub.
- **Downloads** (`lib/core/data/downloads_data.dart`, `lib/screens/addon_downloads.dart`, route `/mdownloads`):
  - A title's ⋯ menu offers Download. It picks a stream as Play does and brings its file down with `dart:io` (no new package) to Videos\Vesper, or the chosen folder.
  - The list shows progress, Stop, Play (through the addons' player, so Continue Watching follows) and Delete.
  - The stream link is never stored, and torrents and `.m3u8` streams are refused.
  - Recorded in SECURITY.md. Test: `test/downloads_test.dart`.
- **Not done:** resuming a download after Vesper closes (a part file is removed), and the TV.

## 2026-11-09: Movies & Shows apart from the provider's films and series

The owner asked for the cousin's layout, from screenshots of it (no code from it).
- **Main side menu** (`lib/screens/nav.dart`, `appNav`):
  - Watch: Home, Sports, Live, Guide, Movies, Series, Multi.
  - Library: Saved, Recordings.
  - "Movies & Shows › Films and series" opens the addons' side.
- **Movies and Series are the provider's films and series again** (`ProviderMedia`). A plain `/movies` or `/series` shows them. With a title, person, list, discover or library ask in the link, the same routes are the addons' pages (`MediaScreen`).
- **Movies & Shows has its own side menu** (`addonNav`): Home `/mhome`, Search `/msearch`, Library `/mlibrary`, Settings `/msettings` (`AddonSettingsPage`, the Movies and Series settings on a page of their own). The menu's foot reads Back to Vesper.
- **The side menu marks Home in Movies & Shows for an addon page opened through `/movies?...`** (`shellPath`). `inAddons(path)` picks the menu.
- **Not done:** the cousin's Downloads, and a separate look (pure black, its own accent). Downloads is new ground; ask before starting.

## Standing rule: the player stays as it is

The owner confirmed on 2026-11-07 that matches play without freezes with engine.dart as restored that day. CLAUDE.md rule 14: do not change the player's opening, buffering, stall checks or reconnects unless the owner asks for that change by name.

## 2026-11-07 (player put back as it was this morning)

- **engine.dart is back to the version from before the screen-awake change** (commit 077f3af^): the owner watched a match without freezes then, and saw freezes after.
  - That version has the frozen-picture check (every second, 12 seconds) and the 12/9-second stall limits.
  - `lib/core/awake.dart` is deleted.
- **The two entries below are superseded:** "frame check removed" and "screen stays on".
- **Still to check:** whether the freezes follow the app or the stream. The log's stall lines tell.

## 2026-11-07 (frame check removed; leagues in Live now)

- **The frozen-picture check is removed** (`_checkFrames` reading mpv's `video-pts` every second). Channels froze every so often after it came in. A property read on libmpv waits for the player's core, which is busy while it loads the stream, so a read every second could hold playback up.
  - The stall check is back to its old shape: every 3 seconds, 12 seconds still, or 9 to start.
- **The screen-awake call stays** (`stayAwake`, a cheap Windows call at most every 20 seconds).
- **Live now on the Sports page:** within each sport the games follow that sport's league order (`inSportOrder` takes the Leagues order), so Premier League comes first in soccer if it is first in Leagues.

## 2026-11-07 (cards for every sport, live in your order, side column filled)

- **Every card has a picture band on a computer** (`game_card.dart`).
  - Duels (tennis, fighting) use the team split, with the players' flags as crests on colours made from their names. Each set's games show before the sets won.
  - Races, golf rounds and other field events get `_event`: a wash in a colour made from the event's name, a large faint sport mark, and the event name with the sport icon. The round, the leader and the networks go under it.
  - A TV keeps the plain cards.
- **Live now on the Sports page follows your sports' order** (`inSportOrder` in `sports_layout_data.dart`, using the order of the sport shelves). Within a sport, games keep their order.
- **The game page's side column fills the preview's height.** The cards that fit beside it no longer count a gap after the last card, so two fit where one did.

## 2026-11-07 (side lists fixed, screen stays on)

- **Side lists see every live game.** The game page asked `otherLive` for only 5 live games of any sport and then sorted them by competition, so other Premier League games were left out. It now asks for up to 80, then shows 10 beside and 8 below.
- **The screen stays on while playing** (`lib/core/awake.dart`, new; called from `Engine._check`).
  - Windows turned the screen off during a match. The stream, with no screen to show on, stalled and was taken for dead, so the app changed channel when the mouse woke the screen.
  - While anything plays, Vesper now calls Windows' `SetThreadExecutionState` (through `dart:ffi`, no new package) at most every 20 seconds. That only resets the idle clock, so the screen goes back to its own settings when playing stops.

## 2026-11-06 (side lists by sport)

- **Also on now:** the games of the same sport, its own competition first (`same` in `game.dart`).
- **Below them:** "More soccer on now" (and so on) holds the rest of that sport, then "Other sports on now" holds the other sports.
- **When no other game of the sport is on,** the other sports fill Also on now.
- **`gameSport` (`sports_data.dart`)** gives a game's sport from its row or its league. game.dart is at 499 lines.

## 2026-11-06 (live edge undone)

- **The live-edge reconnect is undone.** Reconnects again open where FFmpeg chooses, three segments back.
  - Opening at the newest segment (`live_start_index=-1`) left nothing in hand after a reconnect, so matches stopped again about half a minute later, the owner found.
- **The way to tell a weak signal from the app:**
  - The log's "Paused to buffer … Arriving at X Mbps, video needs Y Mbps" lines say whether delivery keeps up.
  - "The stream stalled" and "The picture froze" lines mark the app's own reconnects.

## 2026-11-06 (back to 12, pop-out docks): stall timing restored; pop-out returns to the game page

- **Stall timing back to 12 seconds.** The 3-second rule reconnected too often: channels jumped back and looped more, the owner found.
  - A still picture, or a frozen one by `video-pts`, now reconnects after 12 seconds.
  - The live cushion grows to 8 seconds again.
  - A stream that never starts still tries the next feed after 9 seconds, and the check still runs every second.
- **The pop-out docks back.** Opening the page of the game the pop-out is playing puts that stream back into the page's preview, still running, at its volume (`popOutFeedOf` in `popout.dart`, read by `takePendingPreview`; `GamePreview._open` takes it with `handBack`). A pop-out that records stays out.

## 2026-11-06 (live edge): reconnects open at the newest piece — undone later the same day

- **Reconnects open at the newest piece.** A live reconnect, a retry or a Reload (`play(fresh: true)`) now opens an HLS stream at its newest segment: `_load(edge: true)` sets mpv's `demuxer-lavf-o` to `live_start_index=-1`. FFmpeg's default opens three segments back, which replayed the last few seconds and looked like a jump back.
- **First opens keep the default,** which leaves more in hand to start smoothly.
- **Not covered:** MPEG-TS through the clip relay has no segments, so a jump there would be the channel's own.

## 2026-11-06 (frozen picture, volume, speed) — frozen-picture check removed 2026-11-07

- **Frozen picture.**
  - The clock check missed a picture that froze while the stream's clock ran on, as the preview showed.
  - `_checkFrames` (`engine.dart`) now reads mpv's `video-pts` (the time of the last frame shown) each second. If it has not changed in 3 seconds while playing, the stream reconnects.
  - `estimated-frame-number` was not used, because it follows the clock.
  - The long notes at the top of engine.dart moved to `docs/ENGINE_NOTES.md` to make room; the file is at 595 lines, under the 606 it had.
- **No jump in volume to full screen.** A preview that was heard goes full screen at its own volume (`player.dart` initState). A silent one still comes up at the usual level.
- **Feeds load faster.**
  - New index `listing_start` on `listing(start_at)`, built once in `openDb`.
  - The guide reads for a game's feeds, Live's filter and Home's search now ask for programmes that began in the last 12 hours, so they read a narrow slice through it instead of every day ahead.

## 2026-11-06 (stalls): reconnect after 3 seconds, next feed after 9

- **The owner's choice** (`_check` in `engine.dart`):
  - a live picture still for 3 seconds reconnects (it was 12);
  - a stream that has not started in 9 seconds goes to its next feed (it was 7).
- **The check runs every second** (it ran every 3).
- **The live cushion (`cache-pause-wait`) no longer grows past 2 seconds** (`_mostCushionS`, it was 8), so a cushion never reads as a stall.
- **Watch for:** on a weak connection, more reconnects.

## 2026-11-06 (reload): reload key on the game preview

- **Reload key on the game preview.** It sits beside full screen and plays the same feed again from fresh (`e.play(now, fresh: true)`), as the full player's Reload does.
- **A stall already reloads itself.** The engine reconnects a live stream whose position stops for 12 seconds (`_check` in `engine.dart`), and a stream that never starts tries again after 7.
- **Not caught yet: a picture frozen while the sound goes on.** It would need a frame counter check in engine.dart, which is at its 606-line limit.

## 2026-11-06 (find another channel): Live's search in its own scroll box

- **Other feeds:** now at most 20 (the owner's choice).
- **Find another channel** (`FeedSearch`, `feed_search.dart`) now searches as Live's filter does: `channelPage(ChannelView(filter:))`, by name or by what the guide shows now, up to 300 results.
- **Its own scroll box.** Eight results show at once in a box with its own scroll (a `ListView` with `itemExtent` 71), so the wheel moves the results and not the page. The score and the preview stay in sight.
- **A count line** says how many channels match.

## 2026-11-06 (more feeds): up to 40 feeds; Add to sports rows line up

- **More feeds per game.**
  - A game now lists up to 40 feeds (`_rank` in `finder.dart`, it was 8).
  - The guide search reads up to 400 programmes (it was 160).
  - Bundesliga matched in more spellings (Bundesliiga, Bundesligan…), so a game on many channels lists them.
  - finder.dart stays at 559 lines.
- **Add to sports rows line up.** Each row's name and flag sit in an `Expanded`, so the add mark lines up on every row.

## 2026-11-06 (search fix): no hidden filter after Filter all channels

- **The bug:** "Filter all channels" kept the earlier list with its filter (`_before`), though the field showing that filter was cleared. Clearing the search went back to a filtered list with empty fields, and that unseen filter then went on to other groups.
- **The fix:** `_before` is now kept without its filter. Picking a group carries only the filter the field shows (`_filter.text`).

## 2026-11-06 (marks everywhere): ### parts in All channels; folder headings gone

- **The folder headings are gone.** The owner did not want them, so the block headings over All channels and over a country's list were taken out (`WholeParts`, `LiveBlockHead`).
- **Marking channels split All channels and a country's list too,** as they split a group: a `###### UK ######` row folds its part.
- **`markRowsOn` (`channel_data.dart`) finds them in one SQL pass.** It uses `row_number()` over the list's own order, and also gives where each mark's group ends, so a part never runs into the next group.
- **The parts are kept by list and by `rankedOrder`.**
- **Still unchecked: speed on a 50k list.** It runs once each time the list or the group order changes.

## 2026-11-06 (country list): a press on a country lists all of it

- A press on a country in the sidebar lights it and lists every channel of its groups, through `ChannelView(where: foldWhere(fold, groups))` (`explore_data.dart`).
- The fold's key rides in a SQL comment, which `foldKeyOf` reads back.
- That list shows a heading block per group (`wholeParts` handles a fold's list). It sorts by the ranked group order and also opens the fold.
- A press while it is lit and open closes the fold. A group inside it is still its own list.
- Test: `test/group_rank_test.dart`.

## 2026-11-06 (blocks, guide feeds): All channels in blocks; guide names the competition

**All channels in blocks** (`WholeParts` in `live_sections_data.dart`; `live.dart`; `LiveBlockHead` in `live_tile.dart`)
- The whole list shows a heading row before each block: a country's groups, or a loose group, in the sidebar's order. A press folds the block.
- The headings are not channels. `_row` and the list map rows through `WholeParts.at`, digit jumps through `shown` (opening a folded block), and auto-skip steps past a heading.
- Blocks are counted with the list's own where clause, so they match the rows. Folded blocks share `live.parts_shut` (keys `f:KEY` and `g:ID`).
- Only when the groups are ranked and the list is not filtered, starred or recent. Edit channels sees the plain list.

**Other feeds by competition** (`lib/core/brain/league_names.dart`, new; `finder.dart`)
- A channel whose guide, during the game, names the competition now comes up as "The guide shows <league> at this time" (`Score.guideLeague` = 52).
- Guides' other names count (Liga Profesional for Argentine Primera, LaLiga, Liga de Campeones…).
- The guide search asks for every one of those names. `leagueNamed` also decides when a guide naming one team is trusted.
- finder.dart stays at 559 lines: `_sporty` moved to `sportyChannel` there.

## 2026-11-06 (game page scroll, ends): preview keeps playing; top and bottom

- **The game page keeps its preview playing when scrolled.** It is now a `SingleChildScrollView` with a `Column`, not a `ListView`. The ListView threw the preview away once it left the screen, which stopped it and cut its sound.
- **Right-click in Arrange groups.** It offers "Move to the top" and "Move to the bottom" (`_ends`, `live_arrange.dart`). A country or loose group goes to the ends of the list; a group inside a country goes to the ends of that country.

## 2026-11-06 (feeds): drag feeds, competition marks, hidden list folds

- **Drag a game's feeds.** The feeds on a game page, the best one included, can be dragged onto one another (`FeedDrag`, `game_feeds.dart`).
  - The order is kept per competition in `sports.feed_order.<league>`, the same pref that Move up and Move down already used, and that `FeedKeeper` reads.
  - Feeds found by search do not move.
  - game.dart stays at 499 lines.
- **Add to sports shows each competition's mark.** It shows the logo (`leagueLogo` in `teams.dart`: soccer ids on the score feed's image host, and the big US leagues) and the country's flag after the name (`leagueFlag`). A logo that fails to load shows the sport's icon.
- **Hidden groups at the end of Arrange fold away** behind a header with their count, closed by default.

## 2026-11-06 (hidden list): bring groups back from Arrange; folds per run

- **Hidden groups at the end of Arrange.** Arrange groups ends with "Hidden groups" (`_hidden`, the list's footer). An eye on each shows it again and puts it back in its place.
- **Folds open only for the run.** The sidebar's open folds are now kept in memory only (a static set in `_LiveSidebarState`), so coming back to Live finds them as left, and a fresh start opens with all of them closed. The pref `live.folds_open` is no longer used.
- **Folded parts still kept.** Folded parts inside a group (`live.parts_shut`) are still kept between runs.

## 2026-11-06 (sidebar drag): the real cause, country press, eye, menu stays

- **The real cause.**
  - The Live sidebar also lets you drag groups straight in its list (`DragTitle`), not only in Arrange groups.
  - That drag used the flat group order and knew nothing of folds. A group dropped into another country went back by its name, and a country row could not be dragged at all.
  - It looked like a refresh that worked once.
- **Now `_moveGroup` (`live_side.dart`) reads the folds.**
  - A country row (id `f:KEY`) or a loose group moves as one block onto the block it lands on.
  - A group inside a country moves only among that country's groups, and a note says so otherwise.
  - The list's order is then saved with `setGroupOrder`, which ranks All channels at once.
- **Pressing a closed country opens it and goes into its first group**, unless you are already in one of its groups. A second press closes it.
- **Arrange groups has an eye on each group and each country** to hide it, with Undo (`_hide`, `live_arrange.dart`).
- **The app's left menu no longer has Adaptive** (shrinking to icons): `sideStyles` in `look_data.dart` keeps Always with names (now the default) and Icons only.
- **Tests:** `test/arrange_groups_test.dart` (drags in Arrange, a country and a group inside it) and `test/group_rank_test.dart` (All channels after each of several moves).

## 2026-11-06 (arrange): a whole country moves

- **A fold that was open did not move when dragged.** It dropped among its own open groups, so its place came out the same.
- **The fix:** in Arrange groups, an open fold now closes on pointer down, before the drag starts (`_closedByPress`, `live_arrange.dart`). That press also counts as the tap that closes it.
- **Closing it from `onReorderStart`, mid-drag, breaks the drag.** A probe test showed this, so the fold closes on press instead.
- **A group inside a fold still moves only within its fold,** since the fold comes from its name. To move it to another country, use Country… on the group.

## 2026-11-06 (refresh): order refreshes at once, short messages

- `setGroupOrder` now ranks the groups itself (`rankGroups`) before it tells the app, so All channels redraws in the new order straight away.
- Live also drops its cached pages whenever `rankedOrder` changes.
- Snackbars from `tellUndo` last 3 seconds, Undo or not (`persist: false`).

## 2026-11-06 (home): remove from Continue watching

**Remove from Continue watching** (`lib/screens/continue_menu.dart`, new; `home_data.dart`)
- A right-click, a long press or the remote's menu key on a Continue watching tile offers "Remove from Continue watching".
- `Store.forgetContinue` drops the rows behind the tile:
  - a channel: the `watched` rows of the channel and its other copies of the same feed;
  - a film: the `resume` rows of all its copies (`kin`);
  - a show: the `resume` rows of all its episodes.
- It returns an undo, offered in the snackbar.
- `resumeItem` moved there from home.dart, which shrank to 512 lines.

## 2026-11-06 (order): All channels follows the sidebar

**All channels follows the sidebar.**
- `Store.rankGroups` (`explore_data.dart`) writes the sidebar's order of groups, folds included, into the table `group_rank` (created in `openDb`). Live calls it each time it builds `LiveSide`.
- When it is set, the whole list sorts by `group_rank` and then by place (`_whole` and `channelIndex` in `channel_data.dart`), so Spain's groups come first when Spain is first. In that case it no longer forces `INDEXED BY item_place`.
- The Guide's whole list follows the same order.
- Still unchecked: how fast it is on a very large list, and that moving a channel in "Edit channels" on All channels stays inside its own group.

## 2026-11-06 (guide): search by what is on, programme pictures, a freeze fixed

- **Search by what is on now.**
  - The Live filters and Home's search also find a channel by the programme on it now, from 3 letters on: "south park" finds Comedy Central.
  - Done in `channelClause` (`channel_data.dart`) and `searchChannels` (`title_data.dart`).
- **Programme pictures.**
  - The guide's programme icon is now stored, in `listing.icon` (column added in `openDb`; `importer.dart` writes it). It shows through `now_icon` in `channelSql`.
  - `ChannelArt` shows it on Continue watching and On now when there is no game to show. Without one, the logo stays.
  - It takes effect after the next guide refresh. Recorded in docs/SECURITY.md.
- **Freeze fixed.**
  - Saving the open folds while the sidebar was being drawn called `setPref`, which tells the whole app and broke the build.
  - Folds and parts now save with `Store.keepQuiet` (`live_sections_data.dart`), which writes without telling anyone.

## 2026-11-06 (search): Filter all channels

**Filter all channels** (`live.dart`)
- A second field beside "Filter this list" searches every channel from inside any list (`_searchAll`).
- It remembers the list you were in (`_before`) and goes back to it when the field is cleared.
- Picking from the sidebar, or typing in "Filter this list", ends that search.

## 2026-11-06 (later): folds remembered, auto-skip held and quiet

- **Folds are remembered.**
  - The sidebar's open folds are saved in pref `live.folds_open`.
  - The folded parts inside a group are saved in `live.parts_shut`, keyed by the marking channel's id. Both are newline lists.
- **A fold is no longer locked open.** Going into a group opens its fold once; after that a press closes it, even while you are inside it.
- **A jump to a number in a folded part opens only that part.**
- **Auto-skip no longer scrolls the list** (`_skip` in `live.dart`), so you can look further down while it tries channels.
- **Clicking the preview's Loading or Not playing holds the skip.**
  - The hold is `skipHeld` in `preview_watch.dart` and is shared by the Live and game previews.
  - While held, no next channel is tried; another click lets it go.
  - The text says so: "Click to stop here" and "Stopped on this channel".

## 2026-11-06: parts inside a group, finished games leave Continue watching

**Parts split by marking channels** (`lib/core/data/live_sections_data.dart`, new; `live.dart`, `live_tile.dart`)
- In a group, a channel named like `###### UK ######` (any run of # = * ~ - _ |) starts a part that lasts until the next mark, as World Live Sports is split by country.
- `Store.sectionsOf(view)` finds the marks. It runs only for one group with no filter and needs 2 or more marks.
- The marking row (`LiveSectionRow`) shows the flag, the country name, the count and an arrow. A press folds that part's channels away and brings them back.
- Channels in a part take its country's flag (`LiveChannelTile.country`).
- The list maps rows through `LiveSections.at`, so keys and arrows skip folded channels.
- The channel editor always sees the whole list.
- A jump to a number, or another group, opens every part again.

**Finished games leave Continue watching** (`home_data.dart`, `channel_game_data.dart`)
- A live channel is skipped when its name gives a day that has gone by (Thu 05 Nov), or when `gameNamed` finds its game with state `post`.
- `gameNamed` keeps to the day a name gives, so two channels for the same teams on different days find different games.

Tests: `test/live_sections_test.dart`.

## 2026-11-05 (night): flags on game feeds

- `FlagLogo` (`lib/screens/flag_logo.dart`, new) puts the country flag on a logo's corner.
- `FlagLogo.of(context, logo, id)` looks the country up by channel id (`Store.countryOfItem`).
- Used in:
  - the game page's Best feed and Other feeds (`game_feeds.dart`);
  - the game preview (`game_preview.dart`);
  - the multiview picker (`multi_picker.dart`);
  - Live's channel rows (`live_tile.dart`).

## 2026-11-05 (latest): picked countries, tag folds, Relax

- **Country… in a group's right-click menu** (`lib/screens/live_group_country.dart`, new).
  - Picks the country by hand, or Automatic to read the name again.
  - Saved by group name in pref `live.group_country` (JSON) and read by `readGroupCountries` in `syncKnobs`.
  - A picked country wins over everything, 24/7 and Relax included.
  - Use it for names that do not say their country: Mexico's GENERAL, PELICULA and VIX groups, and Brazil's FORMULA 1 ONBOARDS and FORMULA 1 + MOTO GP.
- **A code after a region's tag counts.** LAT| ARG FANATIZ goes to Argentina.
- **New words and tags.**
  - VIX, TELEVISA and AZTECA mean Mexico.
  - The KU tag and the KURD… words mean Kurdistan, which has no flag.
- **Unknown tags fold together.** A tag that names no country but is shared by two or more groups, as BEE|, folds those groups under the tag (`Fold('tag:BEE')`). `foldLabel` drops the tag inside.
- **Relax.** Groups with RELAX in the name fold under RELAX.

## 2026-11-05 (later): every country

**All countries** (`lib/core/data/countries_data.dart`, new; `explore_data.dart`)
- `worldCountries` adds about 160 countries and territories, each with its ESPN flag code and extra words (HAITIAN, DEUTSCHLAND, PINOY…).
- `moreCountryWords` adds words for the first list.
- Words are matched longest first, so NIGERIA beats NIGER and SOUTH AFRICA beats AFRICA.
- Each country's three-letter flag code also works as a tag (NEP|, HAI|).
- Caribbean (CRB) is a region, so CRB Haiti is Haiti. KSA is now Saudi Arabia, not Arabic.
- A bare code before the name (Np Nepal, CRB Haiti) is dropped from the label. A group that names only its country reads "Channels".
- `countryOf` results are remembered per name, up to 4000 names.
- In the middle of a channel name, two-letter words such as IN:, TO: and ME: are not read as tags.
- Still unchecked: whether ESPN has a flag for every code. When it doesn't, the row shows no flag. Words like GEORGIA, JORDAN or CHAD could mislead.

## 2026-11-05: folds, flags, crests

**Channel groups fold by country and 24/7** (`lib/core/data/explore_data.dart`, `lib/screens/live_side.dart`)
- `foldGroups(groups)` gathers groups under a `Fold`, at the spot of the fold's first group. A fold is a country (flag, upper-case name, total) or 24/7 (clock icon).
- 24/7 wins over country: FR| 24/7 BEIN CINEMA sits under 24/7 with a small French flag.
- A tap opens or closes a fold. It also opens by itself when the current group is inside it.
- `countryOf` reads, in order: the tag (FR|, [DE], LATINO|), a bare first-word code (UK SPORTS), then a country word (FRANCE VIP). Regions (LAT, INT, ASIA, AF) give way to a named country, so LAT| MEXICO is Mexico.
- Latin American countries were added with ESPN flag codes.
- `groupLabel` drops the tag. A group named only for its country reads "Channels".
- `foldMark(fold)` (`lib/screens/live_explore.dart`) is the shared flag, clock or globe mark.

**Arrange groups** (`lib/screens/live_arrange.dart`)
- Shows the same folds. Dragging a fold moves its whole block. An open fold's groups reorder only inside it.
- A to Z and Most channels re-fold after sorting.

**Clean up** (`lib/screens/channel_menu.dart`, at 499 lines, must not grow)
- The "Country or language" tab buckets by `countryOf` and shows the full name and flag.
- The Groups tab shows each group's flag.

**Flag on each channel row** (`lib/screens/live_tile.dart`)
- A small flag sits on the logo's bottom-right corner.
- `channelCountry(name, group)` reads a capital tag anywhere in the channel name first (EXCLUSIVE ES: MLS PPV), then the group. The cached group names live in `Store.countryOfChannel`.

**Team crests on channel tiles** (`lib/core/data/channel_game_data.dart`, `lib/screens/channel_game_art.dart`, `lib/screens/home.dart`)
- `Store.gameNamed(text)` finds a team game whose two teams each have a name word (or a short of 3+ letters) in the programme plus channel title. It looks from 1 day back to 3 days ahead, live games first, then the nearest. The game list is cached for 60 s.
- `ChannelArt` draws `TeamSplit`, in the same side order as the Sports cards. With no match it falls back to `LogoPlate`.
- Used by Home's Continue watching and On now.

**Explore** (`lib/screens/live_explore.dart`, `explore_data.dart`)
- Explore sits at the top of Live: kind chips, country chips with flags, Only these / All but these.
- "Keep as a group" saves the choice in pref `live.smart.<id>`, and the group refills each time it opens. Each channel appears once, on its best copy (`bestCopy`).

Tests: `test/explore_test.dart`.

Still unchecked on a real playlist:
- how the folds and Latin America split come out;
- false matches in `gameNamed` (for example, two games with the same nicknames).

## Earlier this run (before 2026-11-05)

**Sports**
- **Team cards** (`lib/screens/game_card.dart`, `lib/ui/team_split.dart`): a slanted split in the team colours with crests. The colours are read from ESPN into `game.home_color` and `game.away_color` (`scoreboard.dart`, columns ensured in `db.dart`).
- **Spotlight on Home** (`home_spotlight.dart`, `home_data.dart`):
  - game slides come from `board().live`, in a RedZone-like look (big crests, names, scores, Watch live);
  - up to 12 slides;
  - a tune key picks which kinds show (`spotlightKinds`, `setSpotlightShows`).
- **Live now** (`sports.dart`, `sports_layout_data.dart`): one grid in league order (`inLeagueOrder`).
- **Finished games** (`sports_data.dart`): `board()` treats an 'in' game that has a winner, or whose status reads as over, as finished. This was for tennis results that lingered.
- **Game page** (`game.dart`, at 500 lines, must not grow): "More in {league}" first, then "More on now".
- **On the court** (`match_box.dart`, `match_model.dart`, `match_game_stats.dart`): basketball, live only, above the leaders. It is read from the box score `active` flag, with headshot and jersey. Its meaning has not been confirmed on a real game.
- **Pop-out** (`popout.dart`, `game_preview.dart`): carries the game, so Expand goes back to the same game view.

**Live TV**
- **Live sidebar** (`live_side.dart`): Live sports now shelf, Explore shelf, saved explore groups.
- **Channel next feed after 7 s**: a freezing channel offers the next feed.
- **Smooth motion** (`playback.dart`, `engine.dart`, Settings › Playback):
  - off by default;
  - it lagged the audio;
  - a monitor at its real refresh rate (144 Hz) fixed the judder instead.
- **Video** is wrapped in a `RepaintBoundary`.

## Open questions for this area
- Does "On the court" match who is really on the floor?
- Which Explore and fold groups land in the wrong country?
- Do the channel tiles show the wrong crests anywhere?

## Merge with the cousin's project (2026-11-09)

The cousin's project is the base now. From ours, on top of it:

- **Player:** `lib/core/engine.dart` is ours, as rule 14 keeps it. Smooth motion is a switch in Settings, Playback.
- **Live TV:** ours in full: country folds, Arrange (top/bottom, hide with the eye, hidden list at the bottom), group order for All channels (`group_rank`), WORLD LIVE SPORTS ### sections, the second filter, search by what the guide shows, programme pictures, crests and flags. His `live_folds.dart` and `group_folds.dart` are gone.
- **Sports:** finished-game skip, flags and logos on feeds, the feed search box, the finder's 12-hour window and the extra league spellings, the pop-out that docks back to its game, the spotlight. His order of leagues (big ones first, NBA leads) is kept.
- **Movies & Shows:** his module (`lib/screens/watch/`), but it plays in our movies player: `watch_our_player.dart` turns his `WatchPlayArgs` into our `AddonPlayerScreen`. Our player's Sources list asks his addons (`addonLinks()` in `addon_data.dart`, read by `our_addons.dart`). The place is kept in both Continue watchings. His `WatchPlayer` stays for his tests only. Streams that need request headers play without them.
- **Customize on Movies & Shows Home:** the key at the top right opens `watch_customize.dart`: Continue Watching on or off, and each row shown or hidden, renamed, and ordered by arrows or drag.
- **Backups of ours:** tag `ours-before-cousin-merge` in our repo, and `vesper-ours-backup.zip`.

# Progress

## 2026-10-31

- Created Vesper as an original project, separate from the earlier repo.
- Import: 50,000 channels in about 1.3 seconds from a local file.
- All main screens render. The app builds and runs on Windows, and a demo channel played video.
- Fixed: channels sharing a URL overwrote each other; a stall timer that cut off slow starts; a screen test that failed as time passed.
- Added the project docs from the planning template.
- Added the brain: team understanding, guide linking, game-to-channel finding, learning from corrections, and an answer card in Search.
- Fixed: scores used the UTC date, so US evening games could land on the wrong day.
- Built the backlog across Home, Sports, Live, Guide, Player, Multi and Settings with four parallel agents.
- Verified in the running Windows app with demo streams: Home art, real scores and logos, playback, live rewind, the More menu, and the main screens.
- Fixed: import errors could store a provider password; stream URLs passed through a temp file; a refresh could undo a hand-set guide link; a week-long schedule request was rejected, so schedules now load per day.
- Heavy HLS streams now start quickly: Apple's test stream played right away.

## 2026-10-31: every sport, new look, new Guide

- Sports now covers 66 competitions across 15 sports, read live: tennis, golf, racing, fights, rugby and more. Tennis groups by tournament with set scores and flags.
- Boxing, darts, snooker, cycling and other sports with no feed get a page built from channel names and guide listings.
- Search finds players, tournaments and sports directly, corrects spelling from the schedule, and gives tennis its own evidence.
- New look across the app: true black, one gray family, a labelled sidebar, white primary buttons, squircle corners, lighter type.
- Guide rebuilt with a muted preview on top. Clicking a programme shows its details with Watch, Record and Star. Arrow keys move, Enter watches, rows have three sizes, and the current programme's name stays in view.
- Fixed: Live previews held a connection open behind the full player.
- Recording was broken: the libmpv build cannot write files, and it failed without an error. Replaced with `lib/core/recorder.dart`. Checked on the demo stream from the Guide and the player, and the file is valid H.264 and AAC at 1080p.
- Added subtle glass: floating sidebar, player controls and panels, Sports header and keys on artwork.
- Added motion: a sliding sidebar pill and picker thumb, a page rise, a Guide details transition, and sliding player panels. All of it respects the system's reduced-motion setting.
- Accent color can be any color in Settings, with sliders and a hex box.
- Not checked: recording a real live provider stream, and a one-stream account while recording from the player.

## 2026-10-31: match centre, alerts, pop-out, profiles and a premium pass

- Game pages have a match centre: timeline, stats, lineups, players, standings, form, leaderboards and fight cards, showing only what each sport has, and honoring Hide scores.
- Game alerts, follow switches, reminders, and automatic recording when the channel is a sure match. Nothing opens a channel without a press.
- Open to last channel, clips playing inside the app, a Guide time shift, and Follow the action in Multi.
- TMDB title details, off until the owner adds a key. Profiles with separate favorites and history, and a Kids mode with a PIN.
- Sports lists every league under a sport, with tiles and mouse wheel support.
- Surfaces are now translucent over a three-color glow, so glass reads properly across the app.
- The Guide was rebuilt: glass panels, a channel-tinted preview, Up next, Grid and List views, a Style menu, channel search, a live clock, programmes that fill as they play, and a guide-time shift.
- A movable, resizable pop-out player keeps playing while browsing and returns to full size without restarting. Checked with a real mouse drag.
- Not checked: alerts, reminders, Multi following, clips, profiles and Kids mode in the running app, a real TMDB key, or anything on a real provider account.

## 2026-10-31: TV

- Vesper now has a TV mode for Android TV, Google TV and Fire TV, used with a remote alone. On Windows, VESPER_TV=1 turns it on for arrow keys, Enter and Escape.
- Every screen draws on one fixed canvas, so type and tiles grow together and any box looks the same. A rail of icons opens over the page when focus reaches it.
- Focus is settled in one place: a start on every screen, a bright rim, Left to the rail, Back through to asking before exit, and a watchdog so focus never lands on nothing. Text boxes wait for OK before the keyboard opens.
- The player takes channel keys, seeking, number jumps and media keys, and Back closes one thing at a time. Pop-out is off on a TV.
- No live blur or superellipse clips on a TV, with smaller buffers and image cache, all in one place.
- The Android project is ready: TV launcher entry, banner, cleartext, signing from a local key that is never committed. Steps are in [TV.md](TV.md).
- Not checked: the APK has never been built, and nothing has run on a real TV or remote.

## 2026-11-01

- Channels: My groups per profile, Set number with clashes that swap, Edit channels on Live with Top, Up, Down, Number, Add to group, Reset order and drag, Group order, and a Channels settings page. All of it survives a refresh and reaches Live, the Guide, channel up and down and search. A move writes one row, checked on 60,000 channels.
- Guide: hour picker, list picker with counts, Options, Colorful tints from the guide's categories, a guide time for one channel, marked holes in the listings, and five digit numbers that fit.
- Player and Multi: Play from start on Xtream catch-up channels, picture remembered per channel with 2.39:1 added, Copy diagnostics, and a Multi picker with now, next and the channel's own group first.
- Not checked in the running app, on a real TV or on a real provider. Catch-up was tested against a fake server only.
- Sources: a source can now be added seven ways, one shown at a time: paste, sign in by hand, MAC portal, antenna tuner, playlist file, phone, or restoring a backup. Portal and tuner support has only been tested against fake servers written for the tests.
- Any source can carry extra guide links or files, added at add time or later, with its own refresh interval, its own guide time, and a choice to skip the guide it names. Sign-in can be edited in place, and a source has a name, color and icon.
- A private or VPN-only address that does not answer now says to connect to that network first, when adding, refreshing or playing. There are no VPN settings.
- Review matches has six tabs with fast counts, one line per channel, a headline count, a guide time for the source, and accepting all suggestions above a score, with undo.
- Movies and Series show one poster per title. Copies across qualities, languages, categories and sources group by cleaned title and year, with a quiet version count and 4K or 4K HDR badge. Title pages list every version, open the one played last or the best the screen can show, and carry the resume point between versions. Search, Home rows, Saved and Continue watching show one entry per title. A Kids profile never sees an adult copy in a tile, count or list. Pages stay under 10 ms at 186,000 movies in the test. Not checked: a real provider list or a real 4K TV.
- Settings: a grouped rail and an Overview, with Interface, Appearance, Keyboard and input, Playback, Recording, Guide, Sports, Storage, Privacy, Advanced, Support and About. Interface size, six themes, a collapsible and rearrangeable side menu, keys you can change with global shortcuts and a shortcuts sheet, a much deeper Playback page, recording padding in the real scheduler, Delay scores everywhere scores show, feed language and home area in the feed ranking, daily backups, a redacted log with rotation, a saved problem report, and Reset Vesper.
- Not checked in the running app: anything on this list. The libmpv properties and the mouse wheel were tested as far as a test can go. No light theme, loudness leveling, display refresh matching or update check: see the report.

- Every profile or release build needs `--no-tree-shake-icons`. Without it, some icons come out blank, such as Overview, Channels and the antenna.
- Checked in the running app on the demo source: Home, Settings Overview, Sources, Playback, Appearance and Channels, Add a source, Review matches, Movies, Live, the Guide and Sports. The v10 database upgrade ran on the demo data.
- Not checked: any real account, portal or tuner, TV, or the effect of the new player settings on a real stream.

- Adding an account: channels, movies, series and the guide now load at the same time, so the wait is the longest list, not all of them added up. Each list is fetched and read on its own isolate and title reading spreads across cores. A list that fails goes again alone once the others finish.
- A fake account of 57,178 channels, 186,160 movies, 42,000 series and 810,000 programmes went from 32.6 to about 15 seconds, measured in the debug runtime with no network delay. Run it with `flutter test test/bench/import_bench.dart --plain-name bench`.
- Rows now carry their adult and no-guide marks as they are written, rather than rescanning the source after every list. The guide reader is hand written, and read 245 MB in 1.7 seconds. The whole database write takes about 7 seconds of that, and one writer is the floor.
- Not checked: speed against a real provider, or whether a real provider minds four requests at once. A failed list retries alone in case one does.

- A real account loaded in full: about 57,000 channels, 186,000 movies and 50,000 series in about 2 minutes, with no error. It was added by the owner.
- Search: the index found 572 of 574 fox channels, but the screen showed 8 and stopped at 60. Every match can now be reached, with a true count, group filters, and whole names. Typing waits for a pause, games come from their own isolate, and relevance scoring is gone from channel search. A search on the real catalog fell from about 120 ms to 4 ms.
- Sports can be favorited, per profile and in backups. Followed teams get a section at the top.
- Live streams hold 2 seconds first, doubling to 8 with each gap, and dropped connections resume. Each gap is logged. Not yet confirmed on a real stream.
- Shelf codes such as `4K-SC` and `AR-IN-S` no longer stay in titles. They kept copies of a film apart on well over 15,000 titles.
- The Live page has three panes, and the player has a slim glass dock. Checked as renders with the demo source, not on real logos or video.
- Rebuilt `CLAUDE.md` and `docs/` from the owner's planning template: standing rules moved out of chat, and SECURITY, DATA, DESIGN, RUNBOOK, GLOSSARY, FOUNDER_NOTES and two ADRs added.
- Smoothness: on a fake account of about 285,000 items, Home went from about 370 ms to open and 260 ms to rebuild, to about 50 and 20, in the debug runtime. The theme no longer rebuilds with every change, timers no longer rebuild screens under the player, the player opens with no zoom, and the side panel lost a live blur that showed nothing.
- The Standard buffer went from 128 MB ahead and 384 MB behind to 64 and 256, which is about 4 minutes of rewind instead of 6 at 8 Mbps.
- Live and Guide can preview beside a pop-out, muted, after one press.
- Clicks: a Sports tab went from about 150 to 220 ms to about 26 to 41, in the debug runtime. Choices now act on the mouse press, presses show from the pointer itself, and color changes take 70 ms instead of 180. Double click no longer holds single clicks back on Guide cells or the video. The Sports guide search moved off the UI isolate. Not yet felt on the real app.
- Sports are favorited from a right-click menu on their tab, or a long press on a remote, instead of a button beside the picked tab.
- The Multi page says what the account allows, and says plainly when one stream rules Multi out. Not checked against the owner's real limit.
- The Sports header lost its dark bar. It sits on the page at rest, and frosts only once content scrolls under it.
- TV: a separate shell with a top bar, section tiles on Home, Ch + and - that stay inside a list, and voice search with no new dependency.
- First real run, on Android TV and Google TV emulators. Check and add could not be reached by remote, and that is fixed. A test now walks all four directions across the pages, because Down skipped past a button at the far right of a form. Focus now always shows on a TV. The Guide has one toolbar line and a shorter details panel. Movies filters are no longer clipped, posters are one height, and rows fade under the bar.
- A 285,000-item account loaded on a 2 core, 2 GB emulator in under a minute with no network delay, peaking at 542 MB and settling at about 140 MB. Moving around took about 3 ms a frame on a real graphics card. Measured on a desktop CPU, so a real box will be slower.
- Voice: the remote's search key opens Android's speech screen and a spoken word lands in Search, which found 120 fox channels. Not checked on a real microphone.
- Video on Android: a stream opens, audio runs and a decoder starts, but no emulator could show a picture. mpv's normal output could not make a graphics context, and Direct to screen stalled. Not checked on a real box. A device with no video output now says so rather than staying black.
- APKs built for arm and arm64, 32 and 35 MB. Steps for a Xiaomi or onn box are in [TV.md](TV.md).
- Search on every tab: a shared box on Sports, Movies, Series, Saved and Clips, keeping to the open sport or group, with Search everything when it finds nothing. Home's box opens the full search. Live, the Guide, Settings and the Multi picker already had theirs. TV gets a mic beside each box.
- Saved: its query walked the whole library. With 450 saved items on 285,000, each rebuild spent about 240 ms in SQL, now under 4 ms per query. It now builds only what is on screen.
- TV layout, after the owner's review: Sports sections are single sideways rows with shorter cards, three on screen in place of about one and a half. Live rows went from 70 to 56, nine channels on screen, with no page title, and the preview panel is only as tall as its content. Pages lost about 70 px of side margin. A focused card near the top of a page is no longer left cut off.
- The sample channels are out of the app. They live on only in `test/demo_source.dart`, and a library that has them drops them at the next start.
- The loading page now holds on to the remote while Home fills in underneath it.
- Match accuracy, from an audit of the owner's library on a read-only copy. Sports feeds now reject a channel about another sport or pro league, one dated for another day, one naming a different opponent, and "TBD". Event names keep their sponsor-free form only when it still says something, ESPN+ and Paramount+ no longer map to the cable channels, and club names are matched on the part that sets them apart. Of 50 basketball games, wrong feeds went from 18 to none in the sample.
- Guide matching scores a name against the guide with both countries and the channel number in view, in `core/brain/guide_match.dart`. Exact names in an agreed country link on their own as `auto`, which a refresh can still improve. Old weak guesses are judged again and taken off when they turn out to be another country's station. Review matches has Match all with Undo, and its suggestions are worked out again under the new scoring. On the owner's library: 8,155 to 10,773 matched, 421 wrong guesses off.
- The country a channel is from is read however a provider writes it, in its group or its name, and a provider that tags none keeps plain name matching.
- Appearance keeps saved colors: Save color under the rainbow picker adds the color as its own dot, up to twelve, and holding or right-clicking a dot removes it.
- TV Sports: the page edge cut the top of a lit mic or search box, and the sport pills had no room for their rim. Both now keep it, checked by remote presses on the TV build and by a test. On a TV the Sports header is no longer pinned over the cards with see-through glass: it goes up with the page as focus moves down, and comes back when focus goes up to it. Focus still starts on the first game.
- TV remotes: Last or Recall, CC, Audio, Record and Zoom keys reach the player, and a box with no speech service, such as a Fire TV, shows no mic. Samsung and LG are planned in ADR 0011, waiting on the owner.
- Samsung TVs: Vesper builds for Tizen with flutter-tizen and packages as a signed `.tpk`. Playback now goes through Vesper's own `Playback` seam, mpv on Windows and Android and the TV's AVPlay on Samsung, with all 1,028 tests unchanged. Not yet run on a Samsung TV or emulator. The Samsung TV emulator is set up and runs, and `tizen/build-emulator.ps1` builds Vesper for it, but it only installs apps signed with a Samsung certificate, which needs the owner's Samsung account.
- Vesper runs on the Samsung TV emulator, signed with the owner's Samsung certificate. It found three things, now fixed: flutter-tizen pointed SQLite at the wrong folder for a TV, so Vesper stopped at start (`tizen/flutter-tizen-tv-paths.patch`, applied by the build scripts); Up and Down jumped over a text box in a scrolling pane on every TV build (`tvMove`); and a text box's label sat on its edge once it held text (`FieldBorder`). Fonts other than Windows' no longer get Segoe's tight spacing, which crowded letters on TV. The add-a-source pane fades at its bottom edge instead of cutting a box in half.
- Not checked: anything after adding a source on Samsung, since keys stopped reaching Vesper after the emulator's Back closed Samsung's keyboard. To try on a real TV.
- Not checked in the running app: the Match all button and saved colors. Covered by tests, and Match all by running the same code on the copy.

## 2026-11-02, the logo, updates, recordings while closed, and clips (0.1.1 to 0.1.10)

- The logo: the evening star over still water, gold on evening black, in the sidebar, the TV bar, the welcome page, the Windows icon, Android's launcher, adaptive and TV banner, the launch screen and the Samsung icon. VESPER is set in the app's own face. An Inno Setup installer with the logo on its pages, for the current user, closing any running Vesper and removing a copy installed for all users.
- Brand look by default: the Evening theme and Gold accent. Add a source fits on one screen on TV and PC, measured from an unseen tallest copy of the form.
- Updates for friends: builds and `latest.json` in the public `Anarr9/vesper-releases`, read when Vesper opens and hourly; a line drops down across the top, and Update now installs there and then (Windows silently, Android through its installer, Samsung told to update from a computer). Check for updates in Settings. Before installing, a whole copy of the database and every profile goes to `backups\before-updates`; if it fails, nothing installs. `tool/release.ps1` publishes. Android builds carry the permanent release key.
- Recordings, renamed from Clips: scheduled ones run with Vesper closed on Windows, through one Windows task that starts it hidden with `--record`; one recording lock between copies; closing mid-recording hands over in the same file.
- Clips: live MPEG-TS channels play through a loopback relay that keeps about five minutes on disk on one provider connection; Clip saves the last 30 s, 1 or 5 minutes (ADR 0012, schema 11). Checked end to end with the real libmpv on a public stream, and the owner watched a real channel through it.
- The player: a taller dock, a LIVE tag that returns to live, controls that hide 1.3 times sooner (2.3 s PC, 4.6 s TV), and the picture moves the window.
- Everything moved to `D:\Vesper` (RUNBOOK, Where things live). 1,059 tests pass.
- Not checked: Android TV updating itself, a real show recorded with Vesper closed, dragging a maximized window by the picture, clips on HLS channels (not relayed).

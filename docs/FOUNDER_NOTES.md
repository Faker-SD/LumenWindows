# Founder notes

Dated handoffs, newest first. Add one when a session ends or before switching machines: what we did, decisions made, what's next.

## 2027-01-01: Movies never waits for the channels; fewer keys on the left (4.17)

**The owner:** Movies was black and frozen after an update, while Live TV loaded; and the left menu had too many keys.
**Cause, from his log:** the channel list being filed held the database, and each small write of the screens waited up to 8 seconds for it. Those writes no longer wait (ADR 0023, `test/later_writes_test.dart`).
**Menu:** Library, Calendar and Sagas are at the top right of Movies, beside Customize (`watch_top_keys.dart`). A right-click on one, on the left menu, or the switch in Customize puts them on the left instead (`ui.rail_mine`, which travels with the profile's settings).
**Not checked:** on his PC.

## 2027-01-01: a saga begun by any episode (4.16)

A saga counts as begun from the first episode seen of any of its series, not only from a whole season, the same rule as on the phone and the TV (`sagaBegun`). Right-click on a poster also offers "Move to a list…" (the Library's).

## 2027-01-01: 678 sagas (4.15)

The list grew from 264 to 678, series by seasons among them, and the older ones got what they lacked (the new Harry Potter series, Scary Movie 5 and the 2026 one). The list is made in lumen-tv (`tools/dev/sagas.py`) and copied here.

## 2027-01-01: the Calendar's empty squares (4.14)

An add-on gives an address for a picture that may not be there, so a series just out was an empty square. The episode's picture, the show's, metahub's and the poster are now tried in turn (`Airing.wides`). He reported it on the TV; the PC had the same fault.

## 2027-01-01: Sagas as a button, and Anime (4.13)

Sagas has its own place in Movies' menu and a button beside Library and Calendar at the top (his ask). The row is off unless switched on in Customize ("Sagas as a row"). Anime is a kind of its own with 63 families; Dragon Ball and Naruto moved there with their films. A TV's rail has no room for the new place, so it is left out there. Not seen on his PC.

## 2027-01-01: 203 sagas (4.12)

The list grew from 28 to 203 (his ask: all we can). Movies' row shows the ones begun first and 24 at most, with See all: `/watch/sagas`, by kind, with a search by saga or title. What's watched is read from the database in one question (`sagaWatched`), not one for each title. Not seen on his PC.

## 2027-01-01: Sagas (4.11)

Movies has a row of sagas under Continue watching (Marvel, Star Wars, Rocky, Breaking Bad and 24 more) and a page for each (`/watch/saga/:id`): its titles chapter by chapter on one line, in release or story order, how many are seen and the next one. Right-click marks a title watched. The list is `assets/sagas/sagas.json`, written by lumen-tv's `tools/dev/sagas.py`, the same file as the TV's and the phone's; the rules are `core/brain/sagas.dart`, the same as the phone's. It holds names, years and IMDb numbers, no content. Switched off in Customize. Our own look. Not seen on his PC.

## 2027-01-01: the Library's lists (4.10)

The Library has All, Watching, Plan to watch, On hold, Completed and Dropped in place of Saved, Watching and Watched. They sort themselves from what is saved and watched; one moved by hand (its three dots, a right-click, or Lists on its page) stays there till it is watched again. Rules in `core/brain/shelf.dart`, the same file as the phone's. What was chosen by hand is a setting of the profile's own (`watch.shelf_marks`, no new table) and goes to the Lumen account as the row "shelf", so the TV and the phone have it too (SECURITY.md). Opening the Library reads, six at a time, the details of shows whose next episode isn't known yet. A Kids profile still has no Library. Not seen on his PC.

## 2027-01-01: the Calendar (4.09)

Movies has a Calendar (`/watch/calendar`): the month with each day filled by its title's picture and the day's list beside it, or an agenda of what's ahead. It shows saved series and films and the series being watched, with the dates the addons already give; nothing new leaves the PC, and no new table. Rules in `core/brain/calendar.dart`, the same file as the phone's. It is beside Library in every menu; a Kids profile has none. Our own look: if the owner doesn't like it, the layout moves closer to the one he sent. Not seen on his PC.

Three Guide tests in `channel_ui_test.dart` fail when run in the last hour before midnight and pass at any other, with or without this change.

## 2026-12-28: a switch for Lights (4.08)

At the top of Settings, Lights: "Lights with films", on. Off, a film leaves the lights alone and everything set up stays (his ask; TV and phone too).

## 2026-12-28: Alexa from the account (4.06)

His Alexa token is on the TV and he wants it on the PC without looking for it: Settings, Lights, "Use the Alexa from my account". It travels locked with the lists' key (SECURITY.md, ADR 0021). Tried with a pretend account (`lumen_alexa_test.dart`), not on his PC.

## 2026-12-28: Hue, WiZ and LIFX; two Alexa routines are enough; streams asked ahead (4.05)

Lights also finds a Philips Hue bridge and WiZ and LIFX lights (`lights_hue.dart`, `lights_wifi.dart`, the same files on the phone). None tried on a real one: he has none of them. With no "paused" button, a pause says nothing to Alexa. A title's page asks for its streams as it opens, not only when the pointer rests on Play.

## 2026-12-27: Lights, gone over (4.04)

Only on the network it was set up on ("Only at home", on by default); the lights come back when Lumen closes over a film (`onWindowClose`); one unplugged Govee no longer slows the others.

## 2026-12-27: Lights through Alexa (4.03)

Everything he has at home is in Alexa, so Settings, Lights can also press three Voice Monkey buttons, each tied to one of his Alexa routines (ADR 0021). His own account and token, pasted by him. Tried against a pretend server only.

## 2026-12-27: Lights (4.02)

Settings, Lights: Lutron and Govee lights go down with a film on this PC (ADR 0021). His Lutron works from the TV; not tried from the PC, nor any real Govee.

## 2026-12-27: a game starts at once, Back straight to Sports, Reload (4.01)

With "Open a game's addon at once" on, a game pressed shows Loading at once and goes straight into its first addon (`lib/screens/game_entry.dart`); its page is made behind it, and Back shows the game in the preview. New switch under it: "Back goes straight to Sports" skips that page (off by default). Addon games have a Reload key in the player and in the preview. The addons' events are read again every 4 minutes while Sports is open. Not seen on his PC yet.

## 2026-12-26, PC: a game in another window, and THIS GAME first

**Did:** three things the owner asked for.
- **Open in another window**: a right click on a game in Sports (the first addon that has it now, the one used last first) or on an addon in the game's page. It is the pop-out window as Multi already used it (`screens/game_window.dart`, moved out of Multi's keys): a stream that fails goes on to the next, up to four, then the window closes with a word in Lumen. A game's window now opens where the last one was left (`popout.game_window`), and back on this screen when that one is unplugged. `addonEventLinks` stops waiting once the event's own addon has answered.
- **THIS GAME first**: `Feed.own` marks a channel named for both sides, on its day. Those come before the owner's picks, pins and order everywhere a game's channels are listed or one plays by itself (`gameFirst`, `bestMatchOf`), on the TV and the phone too. The owner's stay right after. This replaces "a pick comes before every other feed" (2026-12-02). `Feed` is in `core/brain/feed.dart` now.
- **Multi's lists**: each game's minute comes first in its row.

**Next:** the window was not seen on the owner's PC with a real stream.

## 2026-12-26, PC: lighter between clicks

**Did:** asked for by the owner: make it all faster, and delete what nothing uses. Seen for the first time on his PC (3.82): pages, search and a title's page already open in under a second. What was heavy was the account's sync every two minutes:
- it brought every part down and read it all again; now only what changed (`core/sync/lumen_parts.dart`), and with nothing changed on either side it stops there (`lumen_quiet.dart`; a whole one every sixth time all the same);
- his Live TV lists are still locked on the account with an older code, and this PC tried two codes on them each time, half a second of sums each on the thread that draws; now away from it, and once per change;
- it sent a whole copy of this PC's things for "Sync from…", which no app offers any more: gone from all three, with `LumenTake`;
- it redrew every screen each time; now only when it wrote something. `setPref` and `setWatchPref` do nothing when the value is the same.

Also: a narrow game card shows the teams' names; Sign out is a small key, not the page's big green one; a film from the TV no longer starts its line with a lone dot. `lumen_sync.dart` is under 500 lines (the lists are `lumen_lists.dart`). Two settings pages nothing opened are deleted.

**Next:** the player nobody opens (`watch_player.dart` and its window, about 4,000 lines and its tests) is still here: only tests reach it, but it shares pieces with the one in use, so it needs its own change. Guide tests fail when run near midnight.

## 2026-12-25, PC: what was just watched reaches the TV and the phone

**Did:** the owner watched a moment on the PC and closed Lumen 34 seconds after pressing Play; the TV and the phone never showed it first in Continue watching. His log had no sync between the two. Syncing's times are now `SyncClock` (`core/sync/film_hold.dart`): two seconds after a film is left, and before Lumen closes (hidden, 8 seconds at most, and only with something unsent). The first sync, meant for 6 seconds after opening, came at two minutes, since any change put it off; it no longer does. The hold on syncing over a film (2026-12-23) had been put in a player nobody opens any more: it is now in the one in use.

**Next:** not seen on the owner's devices. The TV asks the account every two minutes while home is open.

## 2026-12-25, PC: the 117 tests that had been failing

**Did:** the owner asked for them to be fixed, or deleted if they no longer served. Most were the tests' own trouble: 67 read a font from one person's PC (now `test/real_fonts.dart`), others read the old look of Live or the bottom menu (they now set it). Real faults they showed, fixed: the side menu was cut off in a low window; two overflows, on Live's top list and on Movies in a narrow window; looking for a source went on asking forever when none answered; a list import could finish after Lumen closed; Up, Down and Top in Edit channels moved a channel past ones of other groups, so it seemed not to move.

**Removed:** the tests of screens and wording that are gone (the commit shows each one). Those whose feature is still there were rewritten.

**Next:** the pop-out asks Windows for its own window, so its tests answer for it. Nothing here was seen on the owner's PC.

## 2026-12-07, Lumen (TV, phone, PC): handoff to a new session

**Did:** a long run of work on all three apps, released as TV v4.03, phone mobile-v2.08 and Windows 2.63 (relayed). Multi on all four, "Are you still watching?", Continue watching keeping series, the VPN key, TV Movies rows, and new Sports and Live TV looks on the phone with the older Sports looks kept selectable.

**Next:** the full handoff (where everything is, how each app is released, the rules, what's open) is in the TV repository: `docs/HANDOFF.md` in `Faker-SD/lumen-tv`. Read it first.

## 2026-11-04, PC: For You, published as 0.1.16

**Did:** published 0.1.16. For You, a built-in group in Live of the person's own local stations, regional sports channels and national channels, ranked by where they live, with a three-step setup (where you live, sports, teams) and a Settings section. Design in `docs/superpowers/specs/2026-11-03-for-you-design.md`, plan in `docs/superpowers/plans/2026-11-03-for-you.md`, decision in ADR 0013.

**Decided:** Kids profiles have no For You (the owner's call). Vesper carries its own city and station lists, so nothing about where someone lives leaves the device. Nearby cities reach about 400 miles, so Los Angeles shows for San Francisco.

**For the Mac, when merging:** all new files, plus small edits to `live.dart`, `live_side.dart`, `channel_menu.dart`, `channel_data.dart`, `my_group_data.dart`, `settings_sections.dart`, `welcome.dart`, `store.dart` and `db.dart`. `db.dart`'s later migrations moved into `db_later.dart` (a `part` of `db.dart`), and `store.dart`'s old-titles step moved into `title_data.dart`; if the Mac changed either spot, keep both changes. Nothing is platform-specific. Run `flutter test` after the merge.

## 2026-11-03, PC: data folder, previews, Live and Sports, for the Mac to merge

**Did:** published 0.1.11 to 0.1.15 from `wip/first-build`.
- The data folder: 0.1.1 had renamed `CompanyName`/`ProductName` in `windows/runner/Runner.rc`, which moved everyone's Windows data and passwords; they are back, with a test, and a copy whose data sat only in `%APPDATA%\Vesper\Vesper` has it moved back at launch (`lib/core/data_folder.dart`, Windows only).
- Games left live from an earlier day get their final score.
- Previews: a volume bar on Live, Guide and game previews (`PreviewVolume` and `previewEngine` in `screens/popout.dart`); volume, not mpv's mute, because a player that starts muted starts at volume 0. Going full screen hands the preview's running engine to the player (`PlayArgs.warm`, `Engine.promote`), so there is no new connection.
- A game's page has its preview top left, the score in the middle and Also on now on the right (`screens/game_preview.dart`).
- Live: a bigger preview, Arrange groups to drag or sort channel groups (`screens/live_arrange.dart`), and Edit channels over the channel list.
- Sports: Customize to order and hide sections (`core/data/sports_layout_data.dart`, `screens/sports_customize.dart`).
- A bigger Back button with a hover (`ui/back_key.dart`).
- Logos whose site's certificate lapsed load over http (`ui/net_image.dart`), and both artwork widgets share that loader.
- Closing hides the window at once and ends the process directly instead of waiting on players (`_Closing` in `main.dart`); each start clears clip buffers earlier runs left.
- Splits to keep big files from growing: `core/engine_types.dart` (BufferSize, Rewind, cacheSpan, MasterCache, re-exported by engine.dart) and `screens/sports_teams.dart` (the Favorites dialog).

**Found:** the Claude desktop app is an MSIX package, so a Vesper that Claude starts keeps its data in `%LOCALAPPDATA%\Packages\Claude_…\LocalCache`, not the owner's real `%APPDATA%`. The owner's whole setup had been there; the Vesper they open from the Start menu is the real one. RUNBOOK, Where things live, says how to look at the real folder. Claude no longer starts Vesper for the owner's own use.

**For the Mac, when merging `wip/first-build` into `wip/macos`:**
- `main.dart`'s `_Closing` changed on both sides. Keep both: hide the window, hand off recordings, close the pop-out, then the Mac's `MpvPlayback.closeAll()` (it waits at most 2 seconds, so closing stays quick), flush the log, `exit(0)`. Without `closeAll` before `exit`, the Mac's crash on closing with video playing may come back.
- `Engine.promote` turns a preview's tile engine into a full player without a new `Playback`, so the Mac's open-player registry keeps counting it once; check that a preview taken full screen and then closed leaves nothing open.
- Most channel logos are plain http. The Mac build has no `NSAppTransportSecurity` exception; check logos show on the Mac, and if they don't, add one.
- Run `flutter test` after the merge (1,073 pass on the PC).

**Next:** the owner tries 0.1.15: full screen from a preview, the volume bar, Arrange groups, Customize Sports. One logo server answers 503 for all its logos (about 5%); nothing to fix on our side unless it stays down. `player.dart`, `sports.dart`, `look.dart`, `art.dart` and `store.dart` are still over 500 lines.

## 2026-11-02, evening: logo, updates for friends, recordings and clips

**Did:** Vesper has its logo everywhere (the evening star over water, gold on evening black) and ships it as the default look. Friends get updates: releases live in the public `Anarr9/vesper-releases` (installers only, no code), every copy checks when it opens and hourly, and a line at the top installs an update with one press. A whole copy of everyone's setup is saved before each update. The installer replaces any older copy. Published 0.1.1 to 0.1.10; 0.1.10 is current. Recordings run with Vesper closed on Windows. Clip saves the last 30 seconds, minute or five minutes of a live channel. The player got a taller dock, a LIVE tag that returns to live, quicker-hiding controls, and window dragging by the picture. Everything on this PC moved to `D:\Vesper`.

**Decided:** No accounts or sync for now; if ever, Cloudflare, and provider logins never leave the device. Clips go through a local relay rather than a new video engine (ADR 0012). Version numbers stay 0.1.x until real-TV testing passes, then 1.0.0. The PC project zip is the full source: only for someone trusted with it.

**Keep safe, off this PC:** `D:\Vesper\certificates` holds the Samsung certificate and the Android release key with its password file. Losing the Android key means everyone reinstalls once. The MacBook needs `android\vesper-release.jks` and `android\key.properties` copied in to build signed APKs.

**Next, on the MacBook:** a macOS version of Vesper, which does not exist yet. Add the macOS platform, get playback working (media_kit's macOS libraries are a new dependency, so ask the owner first), then the Mac's own updates (the Windows installer and Task Scheduler pieces are Windows-only), recording while closed (launchd), and the Keychain for passwords. Sharing it without an Apple Developer account means a Gatekeeper warning for friends. The Android key and Samsung certificate are not on GitHub on purpose; they are needed only to publish Android or Samsung builds from the Mac.

**Then:** test on a real Android TV, Google TV or Fire TV box (Downloader link in RUNBOOK, Release), including Update now. Record a real show with Vesper closed. Clips for HLS channels, and letting Record share the relay's one connection. The test suite leaves its temp folders behind (24,852 were cleared today): the tests should delete them. The Mac's `native-app` and `app-snappy` branches were not on GitHub at the end of today.

## 2026-11-02, Samsung TVs

**Did:** Vesper builds for Samsung TVs (Tizen) from the same code, with flutter-tizen, and runs on a Samsung TV emulator on this PC. Playback goes through Vesper's own `Playback` layer: mpv on Windows and Android, the TV's own player on Samsung. Android remotes' Last, CC, Audio, Record and Zoom keys work in the player, and a box with no voice service, like a Fire TV, hides the mic. Testing on the emulator found and fixed: SQLite in the wrong folder on a TV, Up and Down skipping text boxes on every TV build, labels on the edge of text boxes, and Segoe's spacing crowding other fonts.

**Decided:** the owner accepted the Tizen SDK and Samsung TV SDK licences and made a Samsung certificate (`vesper-samsung`) with their Samsung account. One Samsung package targets 2021 sets (Tizen 6.0) for now. Real logins stay out of testing, as rule 4 says, even when offered: the emulator used a local fake playlist.

**Setup lives on this PC only:** flutter-tizen in `D:\Vesper\tools\flutter-tizen`, the SDK in `D:\tizen-sdk`, Java 8 in `D:\tizen-dl\jre8`, and the certificate in `D:\Vesper\certificates\SamsungCertificate` (all moved from C later that day; see RUNBOOK, Where things live). Back up the certificate: an update on a TV needs the same one. The MacBook would need its own setup, see TV.md, Samsung TVs.

**Next:** on a real Samsung TV from 2021 or later: put it in developer mode, add its DUID to the certificate, install with `sdb install`, and check a picture, the remote's Back after typing, and Ch + and -. Report the flutter-tizen path bug upstream.

## 2026-11-01, match accuracy

**Did:** audited sports and guide matching on a read-only copy of the owner's library, then fixed what it showed. Sports no longer offers another sport's game, a game dated for another day, a game against a different opponent, "TBD" players, a golf event for a tennis one, or the ESPN channel for ESPN+. Guide matching now knows each channel's country from its group and the guide's from its name, and treats a different number as a different station. Only a name confirmed in the same country links on its own. Review matches has Match all, which links everything sure and takes off guesses that were wrong, with Undo. A guide id one provider uses for 433 unrelated channels is ignored.

**Measured on the copy:** guide matches went from 8,155 to 10,773 of about 35,800, with 421 wrong guesses taken off. The copy was deleted afterwards.

**Decided:** bulk accepts are not locked, so a refresh can still improve them. Single Accept and Pick still lock. At the owner's ask, every fix is a general rule rather than tuned to this one account: the country is read however a provider writes its groups or names, and a provider that tags no country keeps plain name matching. See "Built on one account, meant for any" in [ARCHITECTURE.md](ARCHITECTURE.md).

**Next:** the owner presses Match all and looks over the Low confidence tab. A fuller guide source is the bigger lever, see [BACKLOG.md](BACKLOG.md).

## 2026-11-01, search and TV rework

**Did:** Sports, Movies, Series, Saved and Clips have their own search box, with a mic on TV, and Home's box opens the full search. The owner found the first TV pass had too much scrolling and whitespace, so Sports sections are now single sideways rows, Live has tighter rows and no title, and TV pages use more of the width. The Saved page's lag is fixed. The sample channels are gone from the app, and any left in a library go at the next start.

**Next:** the owner reviews the TV layout on the PC or a box. Picture on Android is still unproven.

## 2026-11-01, TV

**Did:** the TV version ran for the first time, on Android TV and Google TV emulators, and a huge fake account loaded on a 2 GB emulator. Fixed what that showed: Check and add could not be reached by remote, focus was invisible on the first button of a page, the Guide left three channel rows, Movies filters were cut off, posters were uneven, and rows stopped dead at the margin. The remote's search key opens speech and a spoken word lands in Search. Built the APKs for real boxes.

**Decided, all open to change:** mpv's normal video output stays the default, with Direct to screen as a choice for slow boxes. The bar is hidden until there is a source. See [ADR 0010](adr/0010-tv-shell.md).

**Not proven:** a picture on Android. The emulators could not show one on any path. A device that can't start video now says so.

**Next:** the owner sideloads `app-armeabi-v7a-release.apk` on a box and tries a channel, following the first section of [TV.md](TV.md). Then the mic, Ch + and -, and speed. The first Windows build with the logo fix and Ch + and - inside a list is ready to open.

## 2026-11-01

**Did:** the owner's real account loaded in full, about 293,000 items in about 2 minutes, after fixing the series timeout. Every failure now gives its specific reason. Adding an account runs in parallel across all cores. Search reaches every match and types smoothly. Sports and teams can be favorited. Live streams hold a cushion through gaps. Title cleanup removes shelf codes, which needs a Refresh to apply. The Live page has three panes, and the player has a slim glass dock. Rebuilt the project's brain and docs from the owner's planning template. Cut dropped frames across the app, and added previews beside a pop-out.

**Decided:** no VPN settings or recommendations. Claude may read the owner's catalog only when asked, never the login. Scheduled refreshes wait while the player is open. Below 1100 wide the Live preview makes way.

**Next:** the owner tries a channel on the new build. If it still buffers, read the pause lines in the log, see [RUNBOOK.md](RUNBOOK.md). Then test the brain on the real account. The open topics in [PLAN.md](PLAN.md) need answers. The code is now in the private repo `Anarr9/vesper-player`.

## 2026-12-22 — speed, the player's opening of films (owner's OK)

The owner asked for everything faster and, asked by name, allowed changing how the player opens films and series,
not channels or live games (rule 14). Done so far, outside `engine.dart`: films and series read their tracks for
0.5 s instead of 2 (`PlayerPrefs.engineProps`, channels unchanged); Play races the next two best sources and takes
the first server that answers when the best is slow (`core/addons/source_race.dart`); the log now says when a
title opened and when it began. Next: read the timings from the log after a few films, then the TV and the phone.

## 2026-12-25: subtitles seen as they're set, and a search that forgives

**Did:** a subtitle sample stays in sight beside Settings, Playback (over it in a narrow window) and in the player's settings (`lib/ui/subtitle_beside.dart`). Settings' search still puts exact words first; with none, it finds the nearest setting: typos, half words, other words for it, Spanish (`lib/core/loose.dart`, the same file as the phone's and matching the TV's `Loose.java`). A result opens its section at that setting and lights it (`lib/ui/found_row.dart`). A new setting needs a line in `_searchable`.

**Tests:** `settings_find_test.dart` passes. On Flutter 3.50.4 in a cloud machine 117 others fail, the same 117 with and without this work.

**Not checked:** the running app on Windows.

**Later the same day:** Settings, Support has Send report, as the TV and the phone do: the report is read, a few words added, and the browser opens a public issue on `Faker-SD/lumen-tv` with it written (`send_report.dart`, `core/report_issue.dart`, the same file as the phone's). SECURITY.md lists it.

## 2026-12-25, night: an addon asked again and again, and K League

**Why:** the owner's PC report (issue 4). **Did:** an addon on the Lumen account whose link isn't an addon rests a day instead of being asked every 2 minutes (`core/data/addon_missed.dart`), and the Addons page names its site, with Try again and Take off my account (`screens/watch/watch_missed.dart`). A server's error (500 and the like) no longer counts as "not an addon". K League 1 isn't on ESPN, so it reads from TheSportsDB (`tsdb/4689`), on all three apps.

**Tests:** `addon_missed_test.dart` passes. The 117 that fail on Flutter 3.50.4 fail the same without this work. **Not checked:** the running app on Windows, a live K League game (the season is over).

## 2026-12-25, late: how things play, and six asks at once

**Did (the owner's OK to all six):** how each source opens, stops and fails is kept on the PC (`core/play_log.dart`, the phone's file too; fed by `core/play_watch.dart` from what the engine says of itself, `engine.dart` untouched) and goes in a report as sums. An addon's server that keeps failing here is passed over where Lumen picks the best stream, never under First addon. The next episode's streams are asked for three minutes before the end. Didn't work is a key in both players (`send_report.dart`). Check Lumen is in Settings, Support (`check_lumen.dart`, `core/check_up.dart`). New versions first is in About: on by itself for the owner's account.

**Tests:** `play_log_test.dart` and `play_watch_test.dart` pass; the whole suite fails the same 117 as before on Flutter 3.50.4. **Not checked:** the running app on Windows, with a real stream.

## 2026-12-26: a game just begun wasn't in the addons on its page

**Why:** the owner saw nothing from Nuvio Live Sports and Sport-O-Hub. Both work: his PC showed them on Wizards v Blazers. **Did:** a game's page and Multi used the addons' kept list, however old, and today's only came at the next look; now a list over 2 minutes old is asked for again first, up to 8 seconds, and the kept one is used only if the addon doesn't answer (`watchFetch`'s `newest`). A Sports Streams event with a blank name reads as its game.

**Not ours:** for Hull City v Liverpool, on at that moment, his own set-up of Nuvio listed nothing live while Nuvio with no set-up had it: what he picked in its Configure page decides it.

**Tests:** `addon_events_fresh_test.dart`, and the whole suite with no failures. **Not checked:** 3.86 on his PC.

## 2026-12-26: Movies' banner reaches behind the first row, and the wheel glides

**Why:** the owner put Movies beside another app and liked its Spotlight, its posters under the mouse and how it moved. Looked at on screen only; nothing of it is in the code. **Did:** the banner's picture fills the window and fades behind Continue watching (`watch_pc_hero.dart`), with the running time, age rating and score in two short lines; its arrows come only with the mouse on it and no longer sit on the logo; the next picture is loaded before its turn. The mouse wheel glides instead of jumping 100 at a time (`ui/smooth_wheel.dart`: Movies, its filtered grid, See all, a title's page); a touchpad is as before. Posters grow 6% over 0.3 s, not 4.5% in 0.18.

**To go back:** `WatchBackdrop(deep:)` and `watchHeroArtHeight` for the picture, `ScrollController` in place of `SmoothWheel`, `grow` in `watch_home_rows.dart`.

**Tests:** `smooth_wheel_test.dart`, two in `watch_home_test.dart` changed for the new lines, and the whole suite with no failures. The banner was drawn here with made-up pictures. **Not checked:** 3.87 on his PC.

## 2026-12-26: collections for everyone, and a trailer that plays once

**Did:** the owner wants everyone to start with Discover, Platform Streaming, Genres and Decades. They were here already but Decades, now added; Genres and Decades sit under the rows. With no TMDB key one card says how to get a free one (`watch_start_note.dart`), in place of nothing. An account with no collections is no longer sent the starting ones: each device has its own. Covers named `lumen:…` are the TV's and phone's own pictures; this PC draws those folders from their titles. A preview or trailer goes back to the title's picture at its end (`PreviewDeck.onEnd`), where a YouTube trailer started over.

**Tests:** new ones in `collections_import_test.dart`, `watch_home_test.dart` and `watch_hover_test.dart`; the whole suite with no failures. **Not checked:** 3.88 on his PC.

## 2026-12-26: Holiday and Year, and the banner's marks can be clicked

**Did:** Movies' menus are now Type, Service, Genre, Holiday and Year (`watch_holidays.dart`), all narrowing together. TMDB keeps a holiday as a keyword, asked by its name once a run. Year is one choice: each year back to 2000, then decades. Typed results narrow by year too. The marks under Movies' banner go to their title when clicked, as Nuvio's do. TMDB's request gate moved to `vesper_catalog_gate.dart`, unchanged, so `vesper_catalog.dart` is under 500 lines.

**Found:** his Nuvio Live Sports link lacks Premier League games because the add-on's own competition choice ("Premier League") doesn't match what it calls them ("England - Premier League"). Nothing to fix here.

**Tests:** new `watch_holidays_test.dart`. **Not checked:** 3.89 on his PC, nor against TMDB itself.

## 2026-12-26: the first addon in the list plays

**Did:** under "First addon in my list" the race between servers could still give the place to a quicker addon below it (the owner: the second in his list always played). Now only that addon's own streams race (`raceRivals`). An episode still goes on with the source of the last one.

**Tests:** a new one in `source_race_test.dart`; the whole suite. **Not checked:** 3.90 on his PC.

## 2026-12-26: a report sent isn't sent again

**Did:** the owner wants problems gone from the list once sent, in the three apps. The PC has no list but its log, so the next report starts after the last one the server took (`vlog.reportSent`, a line in the log itself). The log stays whole.

**Tests:** a new one in `settings_upkeep_test.dart`; the whole suite. **Not checked:** 3.91 on his PC.

## 2026-12-26: scores load sooner

**Did:** the owner finds the scores slow. Competitions with a game on are asked first, then those with one that day, then his own order (`score_order.dart`); it asked the list from its end. Scores show as they come, at most every 1.2 s, where the whole day was waited for. One reading shares its connections. How often scores refresh is unchanged ("Update live scores").

**Tests:** new `score_order_test.dart`; the whole suite. **Not checked:** 3.92 on his PC, nor how many seconds it saves.

## 2026-12-26: First addon, best quality

**Did:** the owner's first addon had a 4K and its 1080p played: "First addon in my list" takes that addon's first stream. A new Autoplay choice, "First addon, best quality" (`firstbest`), takes its sharpest under "Best quality up to" (`sharpestFirst`), waits for that addon, and races only against its own of the same quality. A failed one is followed by its next sharpest, then the next addon's. Off until picked; on the TV and the phone too. To reverse: take `firstbest` out of `watchAutoplayChoices` and `watchAutoplay`.

**Tests:** new ones in `source_race_test.dart` and `watch_go_test.dart`; the whole suite. **Not checked:** 3.93 on his PC.

## 2026-12-27: an addon's games stop by themselves on the PC

**Did:** the owner's report 12: Sports Streams stops a few seconds in with no loading mark, and other addons' games don't open, while the phone plays them. His log: three starts, each still after exactly 24 s, and the first source of each never opening in 8 s. Three causes, none in `engine.dart`, which was not touched.
- The PC's player never sent what an addon says its stream's server must be told (`behaviorHints.proxyHeaders`: User-Agent, Referer). It does now, everywhere an addon's stream plays (`core/addons/stream_headers.dart`), given again at each opening because media_kit clears them. Kept in memory only, never logged. The pop-out window left out any with a comma, which every browser's User-Agent has.
- A game was opened as a film, so nothing reopened it when it ended. It is live now, as Multi had it: the engine reopens it; ending again within two minutes, its next source plays (`ShortEnds`).
- A game was opened at the place it was left at, which shows nothing. It starts at live now.

**Tests:** new `stream_headers_test.dart`; the whole suite; and the real player library against a server of ours that refuses without the headers: nothing before, past 40 s and through three changes of source after. A server that refuses the second playlist ends at 24 s, as his. **Not checked:** 3.94 with his addons. If a game still ends, the log says "The game's stream ended by itself" and whether its addon asks for headers.

## 2026-12-27: which addon plays on a game's page

**Did:** the owner clicked an addon and couldn't tell it was on: nothing marked it, it jumped to the top of the list, and a channel under THIS GAME still read as previewing.
- "From your addons" keeps the person's own order of addons (`addonEventsFor`), whichever answers first or played last. The pref `lumen.game_addon_last` is gone.
- The one in the preview is green, outlined, with moving bars and "In preview" (`AddonEventRow`); while it's being found, "Opening". Clicked again, full screen. The preview says "Preview · <addon>".
- While an addon plays there, no channel is marked, and a click on a channel previews it. A channel previewing is green too, where it was in the accent.
- "Open a game's addon at once" waits for every addon, so it opens the first of the list.

**Tests:** new `game_addon_events_test.dart`; the whole suite; the rows drawn to a picture. **Not checked:** 3.95 on his PC.

## 2026-12-27: a game still ended every 25 seconds (report 13)

**Found:** Sports Streams asks for no headers (3.94's log line said so), so 3.94 fixed other addons at most, not this one. Every source ended at 23 to 27 s, though the phone plays them. The difference is `stream-lavf-o` (`resumeOptions`): over a live list read again on one kept connection that the server closes in between, the reconnect options spoil the next reading and mpv ends the file. Reproduced against a server of ours: with them it ended at 41 to 50 s, without them it played on, and so did the phone's plain way.

**Did:** an addon's game opens without them (`sendHeaders(game: true)`, set as each file loads, after the engine's own options), in the player, Multi and its own window. `engine.dart`, films and Live TV channels keep theirs. To reverse: pass `game: false` in `playAddon`, and drop the line in `game_window.dart`.

**Tests:** the whole suite; the real player library for 150 s on three such servers, with and without. **Open:** Live TV channels that are HLS use the same options and could end the same way; not touched (rule 14).

## 2026-12-27: seen on his PC, 3.96 and after

**Seen (3.96, his PC, his OK):** Sports Streams played 49ers v Chiefs for four and a half minutes with no cut, where 3.95 stopped at 23 s.

**Did (3.97):** what that session showed.
- An addon that lists a game twice ("A vs B", "A at B") has one row; the other is asked when the first has nothing. Not in baseball (`_once`, `_twice`).
- After full screen, the addon's event goes on in the preview, with the source it was on. It never did from a second click: the go page gives its place to the player, so the future it waited on never ended (`addonPlaysFull`).
- An addon's game skips the clip relay (`noClips`): its first source lost eight seconds there.
- A finished game marks no addon as in preview, since its highlights are there; a click opens it full screen.

**Tests:** `game_addon_events_test.dart` grown; the whole suite.

## 2026-12-27: an addon's preview goes full screen as it plays

**Did (3.98, his ask):** the addon preview plays on an `Engine` now, not a `PreviewDeck`, and hands it to the full player (`WatchPlayArgs.warm`) from the row, the picture or the full screen key; closing hands it back (`giveBackAddon`). No second opening either way, and no second connection. Full quality in the preview too, so nothing changes on the way. A preview whose source shows nothing for 14 s takes the next. `engine.dart` not touched.

**Tests:** the whole suite. The hand-over itself needs a real player: to be seen on his PC.

**Then (3.99; 3.98 was built, not put in the update feed):** an addon's preview starts silent, with the volume key channels' previews have, and full screen always starts with sound: his kept volume, or 100 when that is 0. Tests: the 69 files on games, previews and the player, not the whole suite, which passed just before on 3.98.

**Seen (3.99, his PC, his OK):** Hornets v Heat on Sports Streams: the preview silent with its volume key; full screen within a second, with sound, the same stream (one opening in the log); 50 s on with no cut; Esc back to the preview, still playing, silent and green; one row per addon.

## 2026-12-27: pressing a game opens its first addon

**Did (4.00, his ask, all three apps):** Settings → Sports → "Open a game's addon at once" worked only with the lists off. Now, on, pressing a game being played opens full screen the first of the person's addons that has something to play, once a visit; Back shows the game's page with it in the preview. A game not on yet, or finished, opens its page. Given up after 15 s, or when something else was opened meanwhile (`_openFirst`). Off by default. Versions go on as 4.00, 4.01: two digits, since the phone's build number is the version without its dot.

**Tests:** `game_addon_events_test.dart`; the files on games, previews, sports and settings (988 tests), not the whole suite. **Not checked:** on his PC.

## 2026-12-28: problem reports by themselves, on the owner's account

**Did (4.07, his ask, all three apps):** on his account only, an error of Lumen's own, or something that didn't open or kept stopping, sends the problem report by itself (ADR 0022). Settings → Support → Send reports by itself turns it off; nobody else sees that switch. New: `core/auto_report.dart` (the phone has the same file), `core/data/auto_report_data.dart`. Tier 2, easy to change: five stops or 30 s, every five minutes, four a day (`AutoReport.most`, `playsWrong`).

**Not checked:** on his devices. A crash or a freeze of the PC's program isn't told of, only errors it lived through.

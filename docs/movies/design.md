# Movies & Shows: the design

Status: **waiting for the owner's OK**. Written 2026-11-04. The mockup is [mockup.html](mockup.html), and what Nuvio looks like is in [nuvio-tv-reference.md](nuvio-tv-reference.md) and [nuvio-desktop-reference.md](nuvio-desktop-reference.md).

## What it is and why

Movies & Shows is a new part of Vesper for watching films and series through **Stremio addons**: AIOStreams (through the owner's Duck Streams setup), Torrentio, Comet, OpenSubtitles and any other addon. With a debrid service such as TorBox or Real-Debrid behind them, these addons hand back ordinary web links, and Vesper's player already plays those.

Opening it fades into its own look, very close to Nuvio's layout, screens and player. It is for the owner and their friends, and Vesper stays private.

**What success looks like:**
- Paste one Duck Streams link and everything works: rows, show pages, streams and subtitles.
- It feels faster than Nuvio, and plays on the first press.

## Goals

1. **One place for films and series.** The addons and the IPTV account's own movies and series sit together. Each IPTV account gets a switch, "Show this account's movies and series", so the owner can use only their own streaming.
2. **Nuvio's layout and player,** on PC and TV from the first build. Every change lands on both.
3. **Faster than Nuvio** at opening a page, starting a film and moving to the next episode.
4. **Ready for accounts.** Each profile already keeps its own addons, progress and library. Sign-in and sync can come later without changing how anything is saved.

## Not doing

- Building our own all-in-one manager. AIOStreams already is one, and Duck Streams sets it up.
- A torrent engine. Streams that only work as torrents are shown last and marked "Needs a debrid service". The same goes for Usenet links.
- Shipping or recommending any streaming addon. Rule 6 stays.
- Copying Nuvio's code, art or icons. They are GPL, and Vesper stays private.
- Accounts, sync, Trakt and Simkl in the first version. They are planned, not built.

## Would make it a failure even if it worked

- A debrid key or a signed stream link saved to disk, written to the log, or shown in an error. Addon links hold the user's debrid key.
- A wrong episode playing, or resuming the wrong episode. Nuvio users complain about both.
- A spinner where Vesper could have shown the last known rows.

## How it fits into Vesper

- **Getting there.** Vesper's menu gains **Movies & Shows** in place of today's Movies and Series. The screen fades over about 300 ms into the new look.
- **Inside it,** a floating pill at the top holds Home, Search, Library, Settings and the profile. A **Live TV** key goes back to the rest of Vesper.
- **On a TV,** a slim rail on the left holds Home, Search, Library, Live TV and Settings.
- **IPTV movies and series** become one more source:
  - Their rows show on Home under the account's name.
  - When an IPTV copy of a title exists, its show page lists it among the streams as "From your TV provider".
  - An account whose switch is off is left out everywhere.
- **Profiles** are Vesper's own, with their PINs. Addons, progress and library belong to a profile, as Nuvio does it.

## The screens

They follow the Nuvio references closely. Their numbers are the starting point.

1. **Home**
   - A banner showing one title, with logo, details, description, Resume or Play, More info and Add to library.
   - Rows below it: Continue watching, then every addon's lists in the order the user sets.
   - On PC, hovering a poster for a moment opens a card with more about it.
   - On TV, the banner follows the poster in focus.
2. **Show page**
   - The picture fills the page.
   - Play reads "Resume S1E3", followed by round keys for shuffle, watched, library and trailer.
   - For series, season tabs sit above a sideways row of episodes, each showing how far you got. Below them, Cast and More like this.
3. **Pick a stream**
   - The title on the left, and a panel on the right with Resume, then chips: Refresh, All, and one per addon.
   - Streams are grouped by addon. Each one fills in as soon as its addon answers.
   - **Instant** marks streams the debrid service already holds.
4. **Player**
   - Our own controls in Nuvio's arrangement:
     - title at the top left; clock and end time at the top right
     - the timeline with chapter marks
     - round keys for play, next, subtitles, audio, chapters, sources and episodes
   - Skip intro at the bottom left and Up next at the bottom right.
   - Panels slide in for sources and episodes.
   - Nuvio's desktop keys and mouse moves, listed in its desktop reference.
5. **Search.** One field. Results come as rows from every addon that can search, plus the IPTV library.
6. **Library.** What you saved, plus watched and in progress, with filters.
7. **Settings, Addons**
   - Paste a link, or scan a QR code on the TV and paste it from your phone. Vesper's phone pairing already does this.
   - Each addon has a switch, can be reordered, refreshed or removed, and has **Configure**, which opens the addon's own settings page in the browser. This is the Duck Streams and AIOStreams page you already use.
8. **Settings, Playback**
   - Autoplay: Off, Best instant stream, or Same as last time.
   - Preferred quality and language.
   - Subtitle look and audio options.

## Where we beat Nuvio

**Speed**
- **Pages paint at once, even on a cold start.**
  - Rows and show details are kept in the database and shown straight away, then quietly refreshed.
  - Nuvio keeps them in memory only, so every launch waits on the network.
- **Streams are looked up before Play is pressed.**
  - Looking starts as soon as a show page opens, or when the TV focus rests on a poster.
  - Every addon is asked at the same time, and each gets about 8 seconds. Nuvio waits up to 60 seconds for a dead addon.
  - Answers stay for 15 minutes, so going back and forth costs nothing.
- **Play starts on the first press.**
  - The player is warmed up while you browse.
  - The film opens straight at the resume point, not opened then moved.
  - It starts as soon as a little is ready. Nuvio waits for 5 seconds of video.
  - The engine settings are tuned for debrid servers.
- **The next episode has no wait.** Its stream is found at about 80% of the current one, so Up next plays it at once.
- **Pictures load at the size the screen needs,** smaller posters in rows and big ones for banners, through the picture loader we already improved today.

**Reliability**
- **Strict episode matching.**
  - A season pack's file is picked by its season and episode numbers, never by guessing.
  - Resume always carries the exact episode.
- **The PC version is solid from day one.**
  - Nuvio's desktop app is an alpha with known problems in HDR, HEVC and Windows flicker.
  - We already run mpv well on Windows, with hardware decoding, HDR and frame rate handling.
- **Seeking jumps straight to the spot.** Seeking is Nuvio's most reported problem.
- **Autoplay that thinks.**
  - It picks the best instant stream by quality, language and size, the way you set it.
  - It remembers which stream you chose last time, by its name and release group.
  - Nuvio has no "best" mode.
- **Junk is hidden.** AIOStreams' error and statistics entries are filtered out of the list.

**Features Nuvio lacks**
- IPTV and addon copies of the same film, side by side on one page.
- Vesper's brain search across both.
- Multi, picture in picture, and the pop-out window, which already exist in Vesper.

## Keeping secrets safe

- **Where addon links live.** They go in the OS keystore, like provider passwords. The database keeps only the addon's name, what it offers, and a key to look the link up.
- **Stream links are never stored or logged.** "Same as last time" remembers the addon, file name and release group, then asks again for a fresh link when you play.
- **Error wording.** Failures say what went wrong in plain words, from `failure.dart`, and never repeat a link.
- **What leaves the device.** Each addon the user adds is contacted directly. SECURITY.md gains a row for "addons the user adds", like the IPTV provider row.

## How it is built

The layout follows Vesper's usual rules.
- **New code:**
  - `lib/core/addons/` holds the addon client: install, the lists, details, streams and subtitles, plus picking a stream.
  - `lib/core/data/` gets one Store extension per area: addons, library, progress.
  - `lib/screens/movies/` holds the new screens.
  - `lib/ui/` gets the Movies & Shows look, with its own colors and sizes.
- **Database.** A new schema version, 12, adds tables for addons, saved lists and details, the library and watch progress. It comes with a migration and an ADR. The person-owned tables join `personTables`.
- **Engine.** Playback uses the same mpv engine as everything else. Tuning happens in `PlayerPrefs.engineProps()`, with the TV's limits in `Budget`.
- **No new packages,** as far as I can see today.

## Order of work

PC and TV are built together at every step.

1. **Addons and browsing.** Add an addon, Home rows, show pages, search. Movies & Shows appears in the menu.
2. **Streams and playing.** The stream panel, the new player and its panels, resume, autoplay.
3. **Series flow.** Up next, the next episode prepared early, episode progress, Continue watching, the library.
4. **IPTV inside.** The per-account switch, IPTV rows and copies on show pages, brain search.
5. **Extras.** Hover cards with trailers, skip intro where the file has chapters, then Trakt and accounts when you want them.

## Calls I made (tell me if any is wrong)

- **Movies & Shows replaces Movies and Series in Vesper's menu.** The IPTV movies and series move inside it. That is easy to undo.
- **Titles, posters and details come from your addons.** Duck Streams already includes a metadata addon, so there is no TMDB at first, and nothing new leaves the device.
- **Default autoplay is "Best instant stream"** for you. Friends get "Off" until they choose.

## Questions only the owner can answer

1. **Friends without Duck Streams.** Answered 2026-11-05: every profile starts with Cinemeta and OpenSubtitles, as Nuvio does.
2. **Kids profiles.** Should Kids see Movies & Shows at all? I'd hide it from Kids until we add age filters.

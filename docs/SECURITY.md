# Security and privacy

## Threat model

Vesper is an ordinary single-user desktop and TV app. There is no server and no account with us. The realistic risk is leaking a provider login through logs, URLs, backups or commits, or a person on the same Wi-Fi reading what the phone pairing sends. It does not defend against malware already running on the device.

## Secrets

- Provider passwords and portal MAC addresses live in the OS keystore through `flutter_secure_storage`, keyed by source. They are never in SQLite, logs, fixtures or commits.
- Stream URLs hold the password, so they are built at play time, held in memory and never stored. They reach libmpv through `loadfile`, because `player.open()` writes them to a temp file.
- The import isolate receives the password as an argument and nothing else keeps it.
- Portal MAC addresses travel only in the Cookie header, never a URL.
- A provider's own guide link can hold the password, so it stays in memory. Only its results are kept.
- Guide links a user adds are refused if they hold a login.
- Vesper's own TMDB key comes in at build time from a file outside the repo (see [RUNBOOK.md](RUNBOOK.md)) and is hidden from the log. It sits inside the built app, so someone who takes the app apart could read it. It opens only TMDB's public film and TV data, and can be replaced in the next build.
- M3U links are stored as typed. A link holding a login is split into an Xtream account. Other embedded tokens are an open topic in [PLAN.md](PLAN.md).
- A Movies & Shows stream link holds the person's debrid key. On a Windows PC, Pop out hands it from Vesper to its own pop-out window, a second Vesper (ADR 0017), over a private pipe between the two processes (the window's stdin), in memory only. It is never on the command line, in an environment variable, a file or the log, and no message but the one that opens the stream can carry it. The window opens it with `loadfile`, as the full player does, and throws away its own error output unread. Nothing leaves the device for this.
- A download (ADR 0019) writes the film or episode to the download folder; its link never touches the disk. The downloads list keeps the stream by addon, file name and release group, as Continue watching does. Free space and the folder picker ask Windows' own PowerShell, which sends nothing anywhere.

## Logs

`core/log.dart` passes every line through `redact`, which removes hosts, usernames and passwords the Store tells it about. mpv's own output, which prints URLs, reaches the log only with Detailed logging on, and only through `redact`. Error text is never quoted: `plainErrorText` emits only fixed wording. Nothing in the log is sent anywhere.

The clip relay (ADR 0012) listens on the loopback address only, so nothing outside the device can reach it. The address mpv opens holds a random token, never the provider link; the link stays in the relay's memory. The last few minutes of the channel on screen sit in the system's temporary folder while it plays and are deleted with it.

## What leaves the device

Beyond the user's own provider, this is the complete list. Adding to it is a Tier 3 decision. Settings shows it under "What leaves this PC".

| To | What | When |
|---|---|---|
| ESPN public feed (its API address, and its web address for a game's detail: first for soccer, as a fallback for the rest) | Score requests, carrying no user data, and a competition's list of teams for their colours on the Sports board. For a soccer table, also the competition's standings and its season of games, for form and next games | While Sports is enabled |
| TheSportsDB: www.thesportsdb.com, and its image host r2.thesportsdb.com | One day of a competition ESPN does not carry (today the Saudi Super Cup and the K League 1), with TheSportsDB's public free key; carries no user data. Its team badges when shown | While Sports is enabled. Added 2026-12-23 at the owner's request |
| ESPN and flag image hosts | Team logos and player flags, and the country flags on Live's groups and channels (ESPN's flag pictures) | When shown |
| YouTube: googleapis.com search and youtube.com | The two teams and the kickoff time (so only videos put up after it come back), with the owner's own key, then YouTube's embedded player in WebView2, ads included, which sees the internet address like any visit. Without a key, the browser opens the search and Vesper sends nothing itself | Only when the person presses Official highlights on a finished game. Added 2026-11-03 at the owner's request (ADR 0014) |
| API-Football: v3.football.api-sports.io, and its photo host media.api-sports.io | A team's name, with the owner's own key, for its id and its squad's photos | Only with a key saved, when ESPN has no photo of a player on a game's lineups. At most 90 requests a day, each squad kept a week. Added 2026-11-04 at the owner's request (ADR 0015) |
| Stremio addons the user adds (any host they paste) | What the page asks for: a list, a title's id, a search's words. Streams for a film or episode may be asked a moment early, when its page opens or the pointer or remote rests on it (its page since 2026-12-28, the owner's ask for a quicker Play), never for whole seasons. The addon's own link, which can hold the person's debrid key, is kept only in the keystore and never logged | Only while the person uses Movies & Shows, after they add an addon themselves. Vesper adds and suggests none. Added 2026-11-04 at the owner's request (ADR 0016) |
| Cinemeta (v3-cinemeta.strem.io) and OpenSubtitles (opensubtitles-v3.strem.io), the two addons each profile starts with | A list's name, a title's IMDb id, a search's words. Subtitle addons also get the playing file's name and size, to match subtitles to the exact release, as Stremio and Nuvio do (the owner's OK, 2026-11-05). Vesper Catalog also asks Cinemeta for a series' episode list, sending only the show's IMDb id: for anime, so its seasons are numbered the way stream addons, skip times and subtitles expect; for any other show, to add the last episodes of a season TMDB counts as one (2026-11-11, the owner's ask). No account, key or link of the person's | While the person uses Movies & Shows, unless they remove them. Added 2026-11-05 at the owner's request, as Nuvio does (ADR 0016). The anime episode list: when an anime series' page opens through Vesper Catalog, even in a profile without Cinemeta, kept with that page in the addon cache. Japanese animation from 2026-11-06, every series from 2026-11-11, at the owner's request |
| The person's debrid service, through a ready stream link an addon gave | Resting on a poster in Movies & Shows may open that title's ready debrid stream for a muted preview: on a PC's hover card, or on a TV's banner once focus rests. Only a stream the service already has (ranked as Play ranks them, with 1080p and the lighter file first), never a torrent or one it would still fetch. The link holds the person's key and goes to the player in memory only, never logged, kept or shown. The stream is let go when the card closes, the page changes or the player opens | Only while a hover card or TV banner is open, on a device that can afford a second decoder, with motion allowed. About 30 seconds at most. Added 2026-11-05 at the owner's request (ADR 0016) |
| The person's debrid service, through a ready stream link an addon gave | A download of a film or episode the person asked for, from a stream's menu, a title page, the player's More or a season: the same file Play would open, fetched to this PC and written to the download folder (Videos\Vesper at first). Only a ready http(s) stream, never a torrent. The link holds the person's key: it stays in memory while the file downloads, never logged, kept or shown. After a restart the same file is found again through the addons. Subtitles for it come from the person's subtitle addons, as when it plays | Only when the person starts a download, on a PC. Added 2026-11-08 at the owner's request (ADR 0019) |
| IntroDB (api.introdb.app), a free shared list of skip times | An episode's IMDb id, season and number, or a film's IMDb id alone, to learn where its intro, recap and credits are. No account, key, file name or anything about the person. Each answer is kept in memory for the run only | When an episode or film starts playing in Movies & Shows. Added 2026-11-05 at the owner's request (ADR 0016) |
| The clipboard, nowhere else | Removed game feeds as channel names and the provider's number for each, no address, login or host | Only when the person presses Copy cleanup under a game's feeds, to send it on themselves. Added 2026-11-04 at the owner's request |
| YouTube (youtube.com and its video hosts), through youtube_explode_dart | A film's or show's trailer id, as its details name it, to get the trailer's video link, then the video itself, muted, in Vesper's own player. No key, account or anything about the person; YouTube sees the internet address like any visit. The link is kept in memory for an hour | When a hover card's preview starts on a title with a trailer, before a moment of the film. Added 2026-12-03 at the owner's request, as Nuvio does |
| Addresses the provider lists | Channel logos and posters. One whose site's certificate has lapsed is fetched from the same address over http, since it carries no login (`ui/net_image.dart`) | When shown |
| Guide links the user added | A normal download | On refresh |
| images.metahub.space, Stremio's own picture host | A title's IMDb number, for its poster or wide picture: a title whose own has none, and the sagas' (2027-01-01). No key or anything about the person | When shown |
| themoviedb.org (api.themoviedb.org, and its picture host image.tmdb.org) | For Movies & Shows, through Vesper Catalog: a list's name and page, the type, service, genre, holiday and year picked in its menus, a title's IMDb or TMDB id for its details, seasons and pictures, and a search's words, with a key built into Vesper (or the person's own). For who is in what plays, shown when it is paused: the film's or show's IMDb id, then TMDB's own id with the season and episode number, and the cast's photos. No file name, account or anything about the person, and the answer is kept in memory for the run only. For a recent film, when it reaches cinemas and streaming: its IMDb id, then its TMDB id, kept in memory for the run. For the provider's movies and series: one title and year | Vesper Catalog: while the person uses Movies & Shows, unless they remove it. Added 2026-11-05 at the owner's request (ADR 0016). Who is in it: once when an episode or film starts playing in Movies & Shows, while Vesper Catalog is added and on, never for a Kids profile. Added 2026-11-06 at the owner's request. Release dates: once a run for each recent film whose poster, page or streams show, while Vesper Catalog is added and on. Added 2026-11-06 at the owner's request. Provider titles: only with the owner's own key, when a title page opens |
| animefillerlist.com (www.animefillerlist.com) | For Movies & Shows, the Filler tag on anime episodes: its list of shows, then the page of the one show open, named as the list names it. Nothing about the person or what they watch beyond that show, and the answer is kept in memory for the run only | Once a run for the list, and once a run for each anime series whose page or Episodes list opens. Japanese animation from 2026-11-06, every series from 2026-11-11, at the owner's request |
| google.com, in the person's own browser | A cast member's name, when the person clicks them in Movies & Shows (a title's Cast row, or the panel when paused), as a web search. Vesper itself sends nothing; the browser opens the search | Only on that click. Added 2026-11-06 at the owner's request |
| The owner's Supabase project (the Lumen account's server), which opens a public issue on `Faker-SD/lumen-tv` | A problem report: version, system, counts and redacted log lines (links, logins, servers, e-mails and keys taken out twice, by `redact` and `cleanReport`), and what the person writes. The issue shows a short code for the account, never its name. The GitHub key stays in that server's Vault (`tools/server/reports.sql` in lumen-tv), never in an app. If the server doesn't take it, the person may open the same report in their own browser and send it with their own GitHub account | Only when a signed-in person presses Send report, after reading it. Added 2026-12-25 at the owner's request |
| The same, from the player's Didn't work key | The same report, with what the player was doing just then: the addon's name, how long it took to open, its stops, the kind of picture and sound. Never the title, the channel or an address. How things played over two weeks goes in every report as sums and addons' names; a server is kept on this PC as a number only | Only when a signed-in person presses Send report in the question it asks. Added 2026-12-25 at the owner's request |
| The same, by itself | The same report as Send report's, with what went wrong first: an error's kind, or the kind of thing and the addon that didn't open or kept stopping | Only on the owner's own account, with its switch on, never while something plays, four a day at most (ADR 0022). Nobody else's Lumen sends one by itself. Added 2026-12-28 at the owner's request |
| Check Lumen: github.com, the Lumen account's server, each TV source's own server and each addon's | One plain request each, the same Lumen already makes of them: is it there. A source is asked with its own sign-in, only of its own server. Nothing is kept or sent on | Only when a person presses Check. Added 2026-12-25 at the owner's request |
| The person's own lights, on their own network and nowhere else: a Lutron Smart Hub, a Philips Hue bridge, and Govee (with LAN Control on), WiZ and LIFX lights (ADR 0021) | How bright to be, and how bright they are. To find them, each address of this PC's own home network is asked once: a connection to a hub's own ports, or a make's own "who is there" message. Never what plays. Lumen's key for the hub is made here and kept, with the whole of Lights' settings, only in the OS keystore | Finding: only when a person presses Find in Settings, Lights, or when a light set up there has moved. The rest: when a film starts, is paused or ends here, with a light picked. Added 2026-12-27 at the owner's request |
| Voice Monkey (api-v3.voicemonkey.io), a service the person signs up for themselves, which starts their own Alexa routines (ADR 0021) | The person's own token, in the header, and the id of the button they picked for that moment; to list the buttons, the token alone. Never what plays. The token is kept in the OS keystore, never logged or shown, and since 2026-12-28 on the person's Lumen account, locked (below) | Only with a token pasted in Settings, Lights: when it is connected, read again or tried, and when a film starts, is paused or ends here. Added 2026-12-27 at the owner's request |
| github.com, `Faker-SD/lumen-tv` | A plain request for `lumen-windows-test.json`, beside the usual one, carrying no user data | Only where New versions first is on, with the usual update check. Added 2026-12-25 at the owner's request |
| github.com, `Anarr9/vesper-releases` | A plain request for `latest.json`, carrying no user data. The installer or APK is downloaded only when the person presses Update, and its SHA-256 is checked before it runs | When Vesper opens and every hour while open, unless turned off under About. Added 2026-11-02 at the owner's request, for friends' updates |

For You adds nothing to this list. Where a person lives is kept in their own profile file, and the cities and stations it is measured against ship inside Vesper (ADR 0013).

## Android box permissions

"Start Vesper with the TV" uses start-up, a background service and Display over other apps, which the person grants on the box. "Use Vesper as the home screen" lets Vesper see which apps the box has, for its Apps page. Both are off until turned on, and neither sends anything off the device. Vesper asks for no Accessibility permission. See [TV.md](TV.md).

## Phone pairing

While the pairing screen is open, a small server listens on this device's private address on a random port, for at most 10 minutes. The form is encrypted in the browser with ChaCha20 and signed with HMAC-SHA256. The key sits after the `#` in the QR link, which a browser never sends. Only private-range clients get an answer, a form is accepted once, and 5 bad posts end the session. This stops someone listening on the Wi-Fi. It does not stop someone able to tamper with traffic there, because a local page has no certificate. See [ARCHITECTURE.md](ARCHITECTURE.md).

## Kids profiles

`kidsSafe` in `core/kids.dart` is the one definition of what a Kids profile may see, and `liveVisible` and the media filters are built from it. Rows are marked adult as they are written, inside the same transaction as their group, so a Kids profile never sees one unmarked. It works from words in names, so it cannot catch a channel that does not say what it is. The owner can mark groups by hand. A change here is Tier 3.

Kids profiles see the Live sports now group (the owner's call, 2026-11-04). Its channels are listed through `liveVisible` like every list, so it shows only channels Kids may already see. Kids has no For You.

## Backups

A backup holds preferences, stars, follows, favorite sports and manual guide matches. It never holds passwords, and rows that look secret are left out.

## Claude and the real account

See rule 4 in [CLAUDE.md](../CLAUDE.md). The login, host and username are never read, and playback is never tested on the real account.

## Pictures kept on disk (2026-11-09)

On a PC, posters and other pictures are kept in the data folder under
`pictures/`, so they show at once at the next launch. Each file is named by a
SHA-1 of its address, never the address itself, since an address can carry an
addon's key. Nothing leaves the device for this; files unused for 30 days go,
and the folder is kept under 400 MB.

## An addon's Configure page inside Vesper (2026-11-10)

On Windows, Configure in Vesper opens the addon's own settings page in a web
view over the app. The page is the addon's, loaded from the addon's own
address. Vesper adds one script that only listens for the install link the
page hands out (a stremio:// link, a manifest link clicked or copied) and
then saves that link in the keystore, as Add does. Nothing else from the page
is read or kept. Configure in browser stays for anyone who prefers it.

## Ratings through MDBList (2026-11-10)

With an MDBList key saved in Movies & Shows' Playback settings, a title's page
asks api.mdblist.com for that title's ratings, sending its IMDb id and the
key. The key lives in the keystore only; the ratings are kept a week in
ratings.json in the data folder. Without a key nothing is asked.

## Vesper accounts (2026-11-10)

Sync sends a signed-in account's profiles, settings, addon links (which can
hold debrid keys) and Live TV sign-ins (usernames and passwords) to the
owner's own Supabase project, over HTTPS, readable only by that account
through row-level security (docs/sync.md). The sign-in is kept in the
keystore. File paths, the PIN and the Trakt key never leave the device.

Lumen's account (2026-12-21, at the owner's OK): the PC's own keys for TMDB,
MDBList and YouTube go to the owner's Lumen account when the account has none,
as the phone already keeps them there, so they come back after signing out
and reach the phone and the TV. They are the person's own keys to public
film, ratings and video data; never provider logins.

Alexa (2026-12-28, the owner's ask): Voice Monkey's token and the ids of the
buttons go to the Lumen account locked as the Live TV lists are (AES-GCM, the
key from the account's password), so the server cannot read them. Another
device takes them only when the person presses "Use the Alexa from my account".

The Library's lists (2027-01-01, the owner's ask): a title put on a list by
hand goes to the Lumen account with the list, when, and the title's id, kind,
name and poster, so every device has it on the same list. A poster whose link
holds an addon's key is left out.

Continue watching's source (2026-12-24, at the owner's OK): each place in
Continue watching carries the source it played from by name only (the addon's
name, its binge group or season pack's first line, and its release group), so
the next episode on the phone or the TV plays from the same release. Never the
stream's link, which holds a debrid key and expires anyway.

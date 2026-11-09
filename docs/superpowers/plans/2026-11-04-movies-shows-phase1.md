# Movies & Shows, phase 1 (addons and browsing) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A person adds a Stremio addon link, opens Movies & Shows, and browses Home rows, show pages and search in a Nuvio-like look on PC and TV.

**Architecture:**
- A pure-Dart addon client in `lib/core/addons/` speaks the Stremio protocol.
- A Store extension in `lib/core/data/watch_data.dart` keeps addons and a response cache. Both live in the profile's own file, and the addon links themselves live in the OS keystore.
- The screens live in `lib/screens/watch/` under their own `ShellRoute` at `/watch`, so Vesper's side menu goes away and a separate look takes over.
- That look's tokens are in `lib/ui/watch_look.dart`.

**Tech Stack:** Flutter 3.47.9, Dart 3.13.7, `http` (already a dependency), `sqlite3`, `flutter_secure_storage`, `go_router`. No new packages.

**Spec:** `docs/movies/design.md`. The look is in `docs/movies/nuvio-tv-reference.md` and `docs/movies/nuvio-desktop-reference.md`, and the screens are in `docs/movies/mockup.html`.

## Global Constraints

- Nothing from Nuvio's code, art or icons, because it is GPL and Vesper stays private. Only layout, sizes, colors and behavior come from it.
- Addon links hold debrid keys:
  - They live only in the keystore, as `addon-<profileId>-<addonRowId>`.
  - They are never kept in SQLite, written to the log, or put in error text.
  - Each addon's host goes through `vlog.hide`.
- Every failure is worded in `lib/core/sources/failure.dart`, in plain words, and never contains a URL.
- `lib/core` never imports Flutter widgets, `screens` or `ui`.
- Split any file that goes past about 500 lines. A file already over that limit may not grow.
- Each addon request times out after 8 seconds.
- Heavy JSON parsing (more than about 200 KB) runs off the UI isolate through `Isolate.run`.
- Kids profiles do not see Movies & Shows. The menu item and the `/watch` routes are hidden while a Kids profile is open.
- In phase 1 the menu keeps the IPTV Movies and Series items. They move inside Movies & Shows in phase 4.
- Every screen works with a remote: the TV focus rules in `lib/ui/tv.dart` apply, and Back steps out one level.
- Copy rules:
  - No em dashes.
  - Sentence case.
  - The section's name is "Movies & Shows".
- Before calling work done, run `flutter analyze` (only the 2 old Tizen warnings are allowed) and `flutter test`.

## Review Focus

1. **A link pasted with `stremio://`, a trailing `/manifest.json`, a trailing slash or spaces** installs the same addon, and pasting it twice does not add it twice. Tested in Task 2.
2. **An addon that is down or slow** fails alone, and its rows say why. Other rows still show, and nothing waits past 8 seconds. Tested in Tasks 2 and 4.
3. **A cold start with no network** still paints the last known rows and show pages from the cache. Tested in Task 3.
4. **The addon link never reaches the database, the log or an error.** Tested in Task 3 by scanning the profile file and the log lines.
5. **A Kids profile** never reaches `/watch`, even by keyboard shortcut. Tested in Task 5.

---

### Task 1: Stremio types and parsing

**Files:**
- Create: `lib/core/addons/stremio.dart`
- Test: `test/watch_stremio_test.dart`, with fixtures in `test/fixtures/watch/` (a Cinemeta-shaped manifest, catalog and series meta, plus an AIOStreams-shaped stream list). The fixtures are handwritten with invented titles.

**Interfaces:**
- Produces:
  - `class AddonManifest { String id, version, name, description; String? logo; List<String> types; List<AddonCatalog> catalogs; List<AddonResource> resources; bool configurable, configurationRequired; static AddonManifest? parse(Object? json); bool serves(String resource, String type, String id); }`
  - `class AddonResource { String name; List<String>? types; List<String>? idPrefixes; }`
  - `class AddonCatalog { String type, id, name; List<CatalogExtra> extra; bool get searchable; bool get needsExtra; }`, where `needsExtra` means some extra other than `search` and `skip` has `isRequired: true`.
  - `class MetaPreview { String id, type, name; String? poster, background, logo, description, releaseInfo, imdbRating; List<String> genres; }`
  - `class Meta extends MetaPreview { List<MetaVideo> videos; List<String> cast, director; String? runtime; List<String> trailers; }`
  - `class MetaVideo { String id; String title; int? season, episode; String? thumbnail, overview, released; }`
  - `List<MetaPreview> parseMetas(Object? json)`, `Meta? parseMeta(Object? json)`.

- [ ] **Step 1: Write the failing tests.**
  - `parses the cinemeta manifest`: resources, catalogs, and `serves('meta','series','tt0903747')` is true while `serves('meta','series','kitsu:1')` is false.
  - `a resource object overrides types and prefixes`.
  - `catalog extras say what they need`: `searchable` is true for `top`, and `needsExtra` is true for `year`.
  - `metas parse and skip broken rows`: a row with no id or name is dropped, not thrown.
  - `series meta groups videos by season and episode`.
  - `bad json returns null or empty, never throws`.
- [ ] **Step 2:** Run `flutter test test/watch_stremio_test.dart`. Expect it to fail because the types are missing.
- [ ] **Step 3:** Implement `stremio.dart` with only defensive readers: `is String`, `is List` and so on. Unknown fields are ignored.
- [ ] **Step 4:** Run the same command again. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: read Stremio manifests, catalogs and details".

### Task 2: The addon client

**Files:**
- Create: `lib/core/addons/addon_client.dart`
- Modify: `lib/core/sources/failure.dart`. Add `addonFailure(AddonProblem p)` wording, plus an `enum AddonProblem { unreachable, timeout, notAddon, refused, badReply, needsSetup }`.
- Test: `test/watch_client_test.dart`, using `package:http/testing.dart` `MockClient`.

**Interfaces:**
- Consumes: Task 1's types.
- Produces:
  - `String? addonBase(String pasted)`: trims the text, turns `stremio://` into `https://`, strips `/manifest.json` and any trailing `/`, and returns null when the text is not an http(s) URL.
  - `class AddonFailure implements Exception { final AddonProblem problem; String get message; }`, whose `message` comes from `failure.dart`.
  - `class AddonClient { AddonClient(String base, {http.Client? client, Duration wait = const Duration(seconds: 8)}); Future<AddonManifest> manifest(); Future<List<MetaPreview>> catalog(String type, String id, {String? search, int skip = 0, String? genre}); Future<Meta?> meta(String type, String id); String get configureUrl; }`
  - Paths and extras follow the protocol: `/catalog/{type}/{id}/search=..&skip=...json`, with percent-encoding.

- [ ] **Step 1: Write the failing tests.**
  - `addonBase cleans what people paste`. Each of these returns `https://a.example.test/abc`:
    - `stremio://a.example.test/abc/manifest.json`
    - ` https://a.example.test/abc/manifest.json `
    - `https://a.example.test/abc/`
  - `addonBase returns null for text that is not a link`: `hello` and `ftp://x`.
  - `catalog builds the extras path`: with `search: 'game of thrones', skip: 100`, the requested path ends `/catalog/series/top/search=game%20of%20thrones&skip=100.json`.
  - `a 404 manifest is notAddon, a timeout is timeout, a refused connection is unreachable`.
  - `failure text never contains the address`: for every `AddonProblem`, the message does not contain `a.example.test` or `abc`.
  - `configurationRequired manifest reports needsSetup`.
- [ ] **Step 2:** Run `flutter test test/watch_client_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement it. Parse bodies over 200 KB with `Isolate.run(() => jsonDecode(body))`.
- [ ] **Step 4:** Run it again. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: an addon client with plain failures".

### Task 3: Saving addons and a cache that outlives the network

**Files:**
- Create: `lib/core/data/watch_data.dart`, the Store extension `WatchData`.
- Modify: `lib/core/db.dart` / `db_later.dart`. Add person tables to `_personSchema` through a `watchPersonTables` list, and add them to `personTables`. They are `CREATE TABLE IF NOT EXISTS`, so the schema version stays 11.
  - `addon (id INTEGER PRIMARY KEY, addon_key TEXT NOT NULL UNIQUE, manifest TEXT NOT NULL, pos REAL NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, added_at INTEGER NOT NULL)`. Here `addon_key` is the sha256 of the base URL, which spots duplicates without storing the link.
  - `addon_cache (addon_id INTEGER NOT NULL, path TEXT NOT NULL, body TEXT NOT NULL, fetched_at INTEGER NOT NULL, PRIMARY KEY (addon_id, path)) WITHOUT ROWID`. Here `path` is the resource path after the base, such as `catalog/movie/top.json`, which holds no secret.
- Test: `test/watch_data_test.dart`.

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces, on `Store`:
  - `Future<int> addAddon(String pasted, {http.Client? client})`. It returns the row id, or throws `AddonFailure`. A duplicate returns the existing id.
  - `List<WatchAddon> watchAddons({bool enabledOnly = false})`, where `WatchAddon { int id; AddonManifest manifest; bool enabled; double pos; }`.
  - `void setAddonOn(int id, bool on)`, `void moveAddon(int id, int toIndex)`, `Future<void> removeAddon(int id)`. Removing an addon also deletes its keystore entry and its cache rows.
  - `Future<AddonClient?> addonClient(int id)`, which reads the link from the keystore and calls `vlog.hide` on its host.
  - `Future<T?> watchFetch<T>(int addonId, String path, T? Function(Object? json) read, {Duration fresh = const Duration(hours: 6), void Function(T)? onFresh})`. It returns the cached value at once if there is one and calls `onFresh` when a newer one lands. With no cache it waits for the network. A failure with a cache returns the cache. A failure without a cache throws.

- [ ] **Step 1: Write the failing tests.**
  - `adding stores the manifest, not the link`: after `addAddon`, the profile's database file bytes do not contain `a.example.test/abc`, and `readSecret('addon-<p>-<id>')` holds it.
  - `pasting the same addon twice keeps one`.
  - `removing clears the keystore and the cache`.
  - `the cache answers with the network down`: fetch once, switch the `MockClient` to throw, fetch again, and expect the same rows and no throw.
  - `onFresh fires when a newer reply lands`.
  - `kids profiles see no addons`: `watchAddons()` is empty while `kidsLocked`.
  - `the addon host never reaches the log`: after an install with a failing catalog, no `vlog` line contains `a.example.test`.
- [ ] **Step 2:** Run `flutter test test/watch_data_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement it, following `multi_try_data.dart` and `my_group_data.dart` for style. Call `changed()` after each write.
- [ ] **Step 4:** Run it again. Expect PASS. Then run `flutter test test/profiles_test.dart test/backup_test.dart`, which must still pass. Grep for those names first; if they differ, run the tests that cover profiles and backup.
- [ ] **Step 5:** Commit with the message "Movies & Shows: keep addons per profile, links in the keystore, replies cached".

### Task 4: Home rows, details and search, as data

**Files:**
- Create: `lib/core/addons/watch_rows.dart`
- Test: `test/watch_rows_test.dart`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  - `class WatchRow { int addonId; String addonName; AddonCatalog catalog; List<MetaPreview> items; String? problem; }`
  - `extension WatchRows on Store`:
    - `Future<void> loadHomeRows(void Function(List<WatchRow>) onRows)`. Rows come from enabled addons in `pos` order, skipping catalogs that `needsExtra`. Every row starts at once, and `onRows` is called each time any row lands, cached first, then fresh.
    - `Future<Meta?> loadMeta(String type, String id, {void Function(Meta)? onFresh})` asks every enabled addon that `serves('meta', type, id)` at once and takes the first non-null answer, while still caching each one.
    - `Future<void> search(String words, void Function(List<WatchRow>) onRows)` searches every `searchable` catalog at once.

- [ ] **Step 1: Write the failing tests.**
  - `rows come in addon order and skip ones needing extras`.
  - `a dead addon gives a row with a problem, others still fill`: one MockClient path throws, and that row's `problem` equals the timeout wording.
  - `meta takes the first good answer`: addon A sleeps for 2 s and addon B answers at once, so the result is B's, before A finishes.
  - `search asks only searchable catalogs`.
- [ ] **Step 2:** Run the test. Expect FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run the test. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: home rows, details and search from every addon at once".

### Task 5: The Movies & Shows look and its shell

**Files:**
- Create:
  - `lib/ui/watch_look.dart`, holding the `W0` tokens.
    - Colors: bg #0D0D0D, raised #1A1A1A, card #242424, surface #1E1E1E, variant #2D2D2D, text #FFFFFF / #B3B3B3 / #808080, line #333333, accent #F5F5F5, rating #FFD700.
    - Corners: poster 12, card 16, panel 20, pill 999.
    - Motion: focus 180 ms, hero 450 ms, enter 300 ms.
    - Widgets: `WPoster` (2:3, hover scale 1.045 on PC, 2 px white ring on focus), `WPill`, `WRound` (a 52 round key), `WPlayPill` (a white pill with black text).
  - `lib/screens/watch/watch_shell.dart`:
    - PC gets a floating top pill with Home, Search, Settings and the profile avatar. There is no Library until phase 3. A "Live TV" key sits at the top left and a VESPER wordmark at the top right.
    - TV gets a 96-wide left rail with Home, Search, Live TV and Settings. Left from the content's first column reaches it, and Back from content goes to the rail, then to Vesper Home.
    - Entering fades in over 300 ms with `motion()`. Back to Vesper is `context.go('/home')`.
- Modify:
  - `lib/main.dart`: add `ShellRoute(builder: WatchShell)` with `/watch`, `/watch/search`, `/watch/addons` and `/watch/title/:type/:id`, wrapped in a gate that sends a Kids profile to `/home`.
  - `lib/screens/nav.dart`: add `('/watch', 'Movies & Shows', Icons.theaters_outlined, Icons.theaters_rounded)` to Watch, after Sports.
  - `lib/core/data/key_data.dart` and `lib/screens/app_keys.dart`: add `Cmd.watch` on key W.
- Test: `test/watch_shell_test.dart`.

**Interfaces:**
- Produces: `WatchShell({required String path, required Widget child})`, the `W0` tokens, `WPoster(MetaPreview m, {VoidCallback? onTap, FocusNode? node})`, `WPlayPill(String label, {VoidCallback? onTap})` and `WRound(IconData icon, {String tip, VoidCallback? onTap})`.

- [ ] **Step 1: Write the failing tests.**
  - `the menu opens Movies & Shows without Vesper's side menu`.
  - `Live TV goes back`.
  - `a kids profile cannot reach /watch`, by menu and by the W key.
  - `on TV the rail takes Left and Back`, in the style of `tv_test.dart` with `debugTv = true` or the project's TV switch (grep `isTv` overrides in `test/`).
  - `every watch page fits every window size`: add the `/watch` routes to `test/resize_test.dart`.
- [ ] **Step 2:** Run it. Expect FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run `flutter test test/watch_shell_test.dart test/resize_test.dart test/tv_test.dart`. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: its own look, menu and TV rail".

### Task 6: Home screen

**Files:**
- Create: `lib/screens/watch/watch_home.dart` and `lib/screens/watch/watch_hero.dart`.
- Test: `test/watch_home_test.dart`

**Behavior, with numbers from the references:**
- **PC hero:** the height is 0.56 × width, held between 460 and 640, and the backdrop is anchored right.
  - Left fade stops: 1.0 at 0%, .86 at 22%, .5 at 42%, .12 at 62% and 0 at 80%. A bottom fade blends into the background.
  - The text block is 44% wide: a logo up to 120 tall, or the name at 64 sp extra bold uppercase. Then a meta line of type · genre · year, an IMDb rating in #FFD700, and a 3-line description.
  - Keys: `WPlayPill` "Play" (opens the show page in phase 1, since streams arrive in phase 2), "More info" and a round +. The + is hidden until phase 3.
  - The hero shows the first item of the first row and advances every 8 s, with a 400 ms crossfade, while the pointer is not over it.
- **TV hero:** the banner follows the focused poster 450 ms after focus settles, with no buttons, and the rows sit in the bottom 52%.
- **Rows:**
  - The header is 21 sp bold with a round "see all" chevron. "See all" is hidden until phase 3.
  - Posters are 176×264 on PC and 150×225 on TV, 12 apart, in a `Strip0`-like sideways row that loads more at the end with `skip`.
  - A row with a `problem` shows the problem text in one quiet line instead of posters.
- **Empty state, when no addons are added:** "Add an addon to fill Movies & Shows. Paste its link, or use your phone." with a `WPlayPill` "Add an addon" that goes to `/watch/addons`.
- **PC hover card:** after 2 s over a poster, a 420-wide card opens above it, kept 16 from the edges. It shows the art, name, meta, 3 genres, a 3-line description and a "View details" pill. It closes 120 ms after the pointer leaves, and at once on scroll.
- Images use `NetImage` with TMDB-style size swaps when the URL is TMDB (`/original/` or `/w500/` to `/w342/` for posters, `/w1280/` for backdrops). Other hosts pass through unchanged.

- [ ] **Step 1: Write the failing tests.**
  - `empty home offers to add an addon`.
  - `rows from a fake addon show posters`.
  - `a failing row says why`.
  - `the hero shows the first title`.
  - `hovering a poster for 2 s opens the card, leaving closes it`.
  - `on TV the banner follows focus`.
- [ ] **Step 2:** Run it. Expect FAIL.
- [ ] **Step 3:** Implement it. Rows load through `loadHomeRows`. Keep each file under 400 lines.
- [ ] **Step 4:** Run it. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: Home with a banner, rows and hover cards".

### Task 7: Show page

**Files:**
- Create: `lib/screens/watch/watch_title.dart` and `lib/screens/watch/watch_episodes.dart`.
- Test: `test/watch_title_test.dart`

**Behavior:**
- The backdrop is full screen, anchored right, with a 9-stop left fade (1, .95, .84, .70, .52, .34, .18, .07, 0) across 78% of the width and a bottom fade.
- A 48 round back key sits at the top left.
- The text block is 52% wide: the logo or name (78 sp), then year, the season count or runtime, the IMDb rating, the genres and the director or creator, then a 4-line description.
- Keys:
  - `WPlayPill` "Play". It shows "Streams arrive in the next update" as a quiet note in phase 1.
  - `WRound` keys for Trailer (only when `trailers` is not empty) and Watched. Watched is hidden until phase 3.
- Series:
  - Season tabs, with Specials (season 0) last. Picked: white with dark text. Others: #242424 with #B3B3B3 text.
  - A sideways row of 360×202 episode cards: thumbnail, an "EPISODE n" badge, a title, 2 lines of overview, and "runtime · released".
- Cast is a row of names, since the meta has no photos.
- The page paints from the cache at once and refreshes through `onFresh`.

- [ ] **Step 1: Write the failing tests.**
  - `a movie page shows its details`.
  - `a series page lists seasons with specials last`.
  - `picking a season changes the episodes`.
  - `with the network down the cached page still shows`.
  - `TV focus starts on Play and Down reaches the season tabs`.
- [ ] **Step 2:** Run it. Expect FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run it. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: the show page with seasons and episodes".

### Task 8: Search and the Addons page

**Files:**
- Create: `lib/screens/watch/watch_search.dart` and `lib/screens/watch/watch_addons.dart`.
- Modify: `lib/core/pair.dart` and `lib/screens/pair_screen.dart`, only enough to accept a one-field form, "Addon link", for phone paste. Grep `PairForm` first; if it already takes field lists, no change is needed there.
- Test: `test/watch_search_test.dart` and `test/watch_addons_test.dart`.

**Behavior:**
- **Search:**
  - A field waits 300 ms after typing stops, then calls `search()`.
  - Results come as rows of posters per addon catalog.
  - Recent searches (the last 8, a person pref `watch.recent`) show while the field is empty.
- **Addons page:**
  - A field "Paste an addon link", an Install pill and "Use your phone" (the QR code, through PairScreen).
  - Each installed addon has a card: logo (or its first letter), name, version, description, and "n lists · movie, series".
  - Each card has a switch, up and down keys, Refresh, Configure (only when `configurable`; it opens `configureUrl` with `openInBrowser`) and Remove, which asks first.
  - A failed install shows the `AddonFailure.message` under the field.

- [ ] **Step 1: Write the failing tests.**
  - `search shows rows per addon`.
  - `recent searches show when empty`.
  - `install from a pasted link adds a card`.
  - `a bad link says why under the field`.
  - `remove asks first`.
  - `reorder changes home row order`.
  - `the addons page works with a remote alone`.
- [ ] **Step 2:** Run it. Expect FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run it. Expect PASS.
- [ ] **Step 5:** Commit with the message "Movies & Shows: search and the Addons page".

### Task 9: Docs and a fake addon for trying it by hand

**Files:**
- Create:
  - `tool/fake_addon.dart`, a `dart run` HTTP server on 127.0.0.1:7171 serving the Task 1 fixtures, with invented titles and solid-color data-free posters.
  - `docs/adr/0016-movies-and-shows.md`, covering: Stremio addons, its own look after Nuvio, no GPL code, links in the keystore, and per-profile.
- Modify:
  - `docs/SECURITY.md`: a row for "Addons the user adds: contacted directly; their links stay in the keystore".
  - `docs/ARCHITECTURE.md`: a short Movies & Shows section.
  - `docs/adr/README.md`: row 0016.
  - `docs/ROADMAP.md`: phases 1 to 5.
  - `docs/RUNBOOK.md`: how to run the fake addon.

- [ ] **Step 1:** Write `tool/fake_addon.dart`, run it, and paste `http://127.0.0.1:7171/manifest.json` into the Addons page of the test build. Home must fill.
- [ ] **Step 2:** Run `flutter analyze` and `flutter test`. Expect only the 2 Tizen warnings. Any test failures must be only the 4 known late-evening Guide ones, and only when run after 10:30 PM.
- [ ] **Step 3:** Commit with the message "Movies & Shows: ADR 0016, security row, and a fake addon to try it".

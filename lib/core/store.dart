import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'brain/finder.dart';
import 'data/channel_data.dart' show ChannelData;
import 'data/for_you_data.dart' show ForYouData, forYouMarkedPref;
import 'data/title_data.dart' show TitleData;
import 'brain/score_order.dart';
import 'brain/scoreboard.dart';
import 'brain/teams.dart';
import 'data/alert_data.dart';
import 'data/live_proxy_data.dart';
import 'data/backup_data.dart';
import 'data/guide_data.dart' show GuideData, rebuildGuideOffsets;
import 'data/look_data.dart';
import 'data/settings_data.dart';
import 'data/sports_data.dart';
import 'data/sports_layout_data.dart' show SportsLayout;
import 'db.dart';
import 'importer.dart';
import 'kids.dart';
import 'knobs.dart';
import 'library.dart';
import 'log.dart';
import 'sources/espn_scores.dart';
import 'sources/normalize.dart';
import 'sources/portal_client.dart';
import 'sources/xtream_client.dart';
import 'data/later_data.dart';

/// Live channels the user has not hidden, directly or through their category,
/// and that the open profile may see.
final liveVisible = "i.kind = 'live' AND i.hidden = 0 AND (i.category_id IS NULL OR i.category_id NOT IN (SELECT id FROM category WHERE hidden = 1)) AND $kidsSafe";

/// [Store.categories] on any connection, so a large count can run away from the
/// UI isolate.
List<Row0> categoriesIn(Database db, String kind) => q(
  db,
  'SELECT c.id, c.name, ${kind == 'live' ? 'count(i.id)' : 'count(DISTINCT $oneTitle)'} AS n FROM category c JOIN item i ON i.kind = c.kind AND i.category_id = c.id AND i.hidden = 0 WHERE c.kind = ? AND c.hidden = 0 AND $kidsSafeGroup AND $kidsSafe GROUP BY c.id ORDER BY c.my_pos IS NULL, c.my_pos, c.source_id, c.pos',
  [kind],
);

class Playable {
  Playable(this.url, this.live, this.title, {this.itemId});
  final String url;
  final bool live;
  final String title;
  final String? itemId;
}

// Polite to the score feed, and it keeps a slow connection from queuing dozens of replies.
const _scoreRequests = 8;
const _parseAwayAt = 30000;

/// All app state and data access. Passwords live in the OS keystore.
class Store extends ChangeNotifier {
  Store(this.dbPath, this.supportDir, this.recordingsHome) : db = openDb(dbPath) {
    syncGuideShift();
    syncKnobs();
    _hideSourcesFromLog();
    scheduleMicrotask(_dropSample);
    vlog.info('app', 'Lumen $vesperVersion started on ${Platform.operatingSystem}');
    _timer = Timer.periodic(const Duration(seconds: 30), (t) {
      _nudge();
      if (t.tick % 2 == 0) refreshScores(onlyActive: true);
      if (t.tick % 60 == 0) refreshScores();
      if (t.tick % 360 == 0) refreshScores(days: 8);
      if (t.tick == 2 || t.tick % 20 == 0) refreshDue();
      // Channels from before For You are read once, after start-up settles.
      if (t.tick == 1 && pref(forYouMarkedPref) == null && hasSource) unawaited(markForYou());
      if (t.tick == 4 || t.tick % 120 == 4) unawaited(autoBackup().catchError((Object _) {}));
      alertTick(t.tick);
    });
    _liveAt = nowS();
    _quick = Timer.periodic(const Duration(seconds: 5), (_) {
      releaseScores();
      liveScoreTick(nowS());
    });
    refreshScores(days: 8);
    if (pref(titlesPendingPref) != null) settleOldTitles();
  }

  // Time passed or a score moved. The screens under the full player can wait for
  // it to close.
  void _nudge() {
    if (!playerOnTop) notifyListeners();
  }

  /// The full player closed, so everything under it catches up.
  void caughtUp() {
    if (!_closed) notifyListeners();
  }

  final String dbPath;
  final String supportDir;

  /// The recordings folder until Settings chooses another. See [recordingsDir].
  final String recordingsHome;
  final Database db;
  final _vault = const FlutterSecureStorage();
  final _secrets = <int, String>{};
  final _portals = <int, PortalClient>{};
  late final Timer _timer;
  bool _closed = false;
  late final Timer _quick;
  int _liveAt = 0;
  final _held = HeldBack<List<Row0>>();
  late final scout = Scout(db);
  final alertBook = AlertBook();

  /// The Guide time this connection reads with. See guide_data.dart.
  int? guideShiftOn;

  /// Whether this connection's reads include a source's own guide time.
  bool guideMovedOn = false;

  /// Filled by `sourceColors`.
  Map<int, String>? sourceMarkCache;

  String? stage;
  int stageCount = 0;
  String? lastError;

  List<Row0> sql(String s, [List<Object?> a = const []]) => q(db, s, a);
  String? pref(String name) => later.pref(name) ?? sql('SELECT value FROM pref WHERE name = ?', [name]).firstOrNull?['value'] as String?;
  void setPref(String name, String value) {
    if (pref(name) == value) return; // the same again: nothing to write, and no screen to draw again
    later.putPref(name, value);
    changed();
  }

  /// For Store extensions in lib/core/data: tells open screens the data moved.
  /// A backup can bring in a new Guide time, so that is checked on the way.
  void changed() {
    sourceMarkCache = null;
    syncGuideShift();
    syncKnobs();
    notifyListeners();
  }

  /// For Store extensions: secrets that belong in the OS keystore, never in SQLite.
  Future<String?> readSecret(String name) => _vault.read(key: name);
  Future<void> writeSecret(String name, String? value) => value == null ? _vault.delete(key: name) : _vault.write(key: name, value: value);

  /// For Store extensions that finish after the screen has gone.
  bool get closed => _closed;

  /// Where recordings and exported files go. Settings can move it.
  String get recordingsDir => pref('recording.dir') ?? recordingsHome;

  /// Providers' hosts and account names never reach the log.
  void _hideSourcesFromLog() {
    for (final r in sql('SELECT host, username, url FROM source')) {
      vlog.hide([Uri.tryParse('${r['host'] ?? ''}')?.host, r['username'] as String?, Uri.tryParse('${r['url'] ?? ''}')?.host]);
    }
    for (final r in sql('SELECT url FROM source_guide')) {
      vlog.hide([Uri.tryParse('${r['url']}')?.host]);
    }
  }

  bool get hasSource => sql('SELECT 1 FROM source LIMIT 1').isNotEmpty;

  Future<String?> _import(ImportJob job) async {
    lastError = null; db.execute('PRAGMA wal_autocheckpoint = 0'); // the import's big disk work isn't the screens' connection's
    vlog.info('import', 'Started a ${job.type} source');
    await for (final e in runImport(job)) {
      stage = e.finished ? null : e.stage;
      stageCount = e.count;
      if (e.error != null) lastError = e.error;
      if (closed) return lastError; notifyListeners(); // closed while it read: nothing left to tell
    }
    // The import may have moved which guide ids a source's guide time covers.
    syncGuideShift(); db.execute('PRAGMA wal_autocheckpoint = 1000');
    _hideSourcesFromLog();
    refreshLiveHosts();
    await markForYou();
    vlog.info('import', lastError == null ? 'Finished' : 'Failed: $lastError');
    return lastError;
  }

  int _addSource(String name, String type, {String? host, String? username, String? url, List<String> guides = const []}) {
    db.execute('INSERT INTO source (name, type, host, username, url) VALUES (?, ?, ?, ?, ?)', [name, type, host, username, url]);
    final id = db.lastInsertRowId;
    for (final g in guides) {
      db.execute('INSERT OR IGNORE INTO source_guide (source_id, url) VALUES (?, ?)', [id, g]);
    }
    _hideSourcesFromLog();
    refreshLiveHosts();
    return id;
  }

  Future<String?> addXtream(String host, String username, String password, {List<String> guides = const []}) async {
    final base = host.trim().startsWith('http') ? host.trim() : 'http://${host.trim()}';
    final name = Uri.tryParse(base)?.host ?? 'Account';
    final id = _addSource(name, 'xtream', host: base, username: username.trim(), guides: guides);
    _secrets[id] = password;
    vlog.hide([password]);
    await _vault.write(key: 'source-$id', value: password);
    return _import(ImportJob(dbPath: dbPath, sourceId: id, type: 'xtream', host: base, username: username.trim(), password: password, agent: netAgent));
  }

  Future<String?> addPlaylist(String url, {String? guideUrl, List<String> guides = const []}) async {
    final name = Uri.tryParse(url)?.host ?? 'Playlist';
    final id = _addSource(name.isEmpty ? 'Playlist' : name, url.startsWith('http') ? 'm3u' : 'file', url: url, guides: [?guideUrl, ...guides]);
    return _import(ImportJob(agent: netAgent, dbPath: dbPath, sourceId: id, type: 'm3u', url: url));
  }

  /// A portal's MAC address is its password, and is stored the same way.
  Future<String?> addPortal(String address, String mac, {List<String> guides = const []}) async {
    final base = portalBase(address);
    final name = Uri.tryParse(base)?.host ?? 'Portal';
    final id = _addSource(name, 'portal', host: base, guides: guides);
    _secrets[id] = mac;
    await _vault.write(key: 'source-$id', value: mac);
    return _import(ImportJob(agent: netAgent, dbPath: dbPath, sourceId: id, type: 'portal', host: base, password: mac));
  }

  Future<String?> addTuner(String base, String name, {List<String> guides = const []}) async {
    final id = _addSource(name, 'tuner', host: base, guides: guides);
    return _import(ImportJob(agent: netAgent, dbPath: dbPath, sourceId: id, type: 'tuner', host: base));
  }

  /// Puts a new password or MAC address in the keystore, and lets go of anything
  /// signed in with the old one.
  Future<void> setSourceSecret(int id, String value) async {
    _secrets[id] = value;
    await _vault.write(key: 'source-$id', value: value);
    dropPortalSession(id);
  }

  void dropPortalSession(int id) => _portals.remove(id)?.close();

  Future<ImportJob> _job(int id, {bool guideOnly = false}) async {
    final s = sql('SELECT * FROM source WHERE id = ?', [id]).first;
    final type = s['type'] as String;
    final secret = type == 'xtream' || type == 'portal' ? await _secret(id) : null;
    return ImportJob(agent: netAgent, dbPath: dbPath, sourceId: id, type: type, host: s['host'] as String?, username: s['username'] as String?, password: secret, url: s['url'] as String?, guideOnly: guideOnly);
  }

  Future<String?> refresh(int id) async => _import(await _job(id));

  /// Fetches a source's guides and nothing else.
  Future<String?> refreshGuide(int id) async => _import(await _job(id, guideOnly: true));

  Future<void> removeSource(int id) async {
    db.execute("DELETE FROM find WHERE ref LIKE 's$id:%'; DELETE FROM pref WHERE name IN ('multi.worked.$id', 'multi.byhand.$id')");
    db.execute('DELETE FROM source WHERE id = ?', [id]);
    rebuildGuideOffsets(db);
    dropPortalSession(id);
    _secrets.remove(id);
    await _vault.delete(key: 'source-$id');
    syncGuideShift();
    notifyListeners();
  }

  Future<String?> _secret(int id) async {
    final s = _secrets[id] ??= (await _vault.read(key: 'source-$id')) ?? '';
    vlog.hide([s]);
    return s;
  }

  /// Empties the keystore of everything Vesper put there.
  Future<void> wipeSecrets() async {
    _secrets.clear();
    await _vault.deleteAll();
  }

  /// Groups with what is in each. Movies and Series count titles, not copies.
  List<Row0> categories(String kind) => categoriesIn(db, kind);

  /// Channels for a list. Paged, so 50,000 rows never load at once.
  List<Row0> channels({int? category, String filter = '', int limit = 300, int offset = 0, bool starredOnly = false}) {
    final where = <String>[liveVisible];
    final args = <Object?>[];
    if (category != null) {
      where.add('i.category_id = ?');
      args.add(category);
    }
    if (filter.isNotEmpty) {
      where.add('COALESCE(i.custom_name, i.title) LIKE ?');
      args.add('%$filter%');
    }
    if (starredOnly) where.add('i.id IN (SELECT item_id FROM star)');
    return sql('${channelSql(nowS())} WHERE ${where.join(' AND ')} ORDER BY $chanOrder LIMIT ? OFFSET ?', [...args, limit, offset]);
  }

  int channelCount({int? category}) => sql("SELECT count(*) n FROM item i WHERE $liveVisible ${category == null ? '' : 'AND i.category_id = ?'}", [?category]).first['n'] as int;

  Row0? channel(String id) => sql('${channelSql(nowS())} WHERE i.id = ?', [id]).firstOrNull;

  /// Channels with something on, for Home's hero and guide rows.
  List<Row0> onNow({int limit = 12}) {
    // Ids first: full rows are quick for a page and slow to sift through whole.
    final want = limit * 4;
    final ids = {
      for (final r in sql('SELECT i.id FROM watched w CROSS JOIN item i ON i.id = w.item_id WHERE $liveVisible ORDER BY w.at DESC LIMIT ?', [want])) r['id'] as String,
      // In list order, so it stops as soon as it has enough.
      for (final r in sql('SELECT i.id FROM item i INDEXED BY item_place WHERE $liveVisible AND EXISTS (SELECT 1 FROM listing x WHERE x.guide_id = i.guide_id) ORDER BY $chanOrder LIMIT ?', [want])) r['id'] as String,
    };
    final seen = <Object?>{};
    return channelRows(ids.toList()).where((r) => r['now_title'] != null && seen.add(r['feed'])).take(limit).toList();
  }

  /// Programmes as they show on a channel. [shiftS] is its own guide time.
  List<Row0> listings(String guideId, int from, int to, {int shiftS = 0}) =>
      sql('SELECT start_at + ? AS start_at, end_at + ? AS end_at, title, kind FROM listing WHERE guide_id = ? AND end_at > ? AND start_at < ? ORDER BY start_at', [shiftS, shiftS, guideId, from - shiftS, to - shiftS]);

  List<Row0> media(String kind, {int? category, String filter = '', int limit = 200}) {
    final args = <Object?>[kind];
    var s = "SELECT i.id, i.title, $tileColumns, i.rating FROM item i WHERE i.kind = ? AND ${mediaShownAs('i')} AND ${firstCopy('added_at', inCategory: category != null)}";
    if (category != null) {
      s += ' AND i.category_id = ?';
      args.add(category);
    }
    if (filter.isNotEmpty) {
      s += ' AND i.title LIKE ?';
      args.add('%$filter%');
    }
    return sql('$s ORDER BY i.added_at DESC, i.title LIMIT ?', [...args, limit]);
  }

  Row0? item(String id) => sql('SELECT i.*, (SELECT 1 FROM star s WHERE s.item_id = i.id) AS starred FROM item i WHERE i.id = ?', [id]).firstOrNull;

  /// Xtream shows list their episodes only when opened.
  Future<List<Row0>> episodes(String showId) async {
    final have = sql('SELECT * FROM episode WHERE show_id = ? ORDER BY season, number', [showId]);
    if (have.isNotEmpty) return have;
    final show = item(showId);
    if (show?['remote_id'] == null) return const [];
    final sid = show!['source_id'] as int;
    final src = sql('SELECT host, username FROM source WHERE id = ?', [sid]).first;
    final c = XtreamClient(base: src['host'] as String, user: src['username'] as String, password: (await _secret(sid)) ?? '');
    try {
      final info = await c.seriesInfo(show['remote_id'] as String);
      final seasons = info['episodes'];
      if (seasons is Map) {
        seasons.forEach((season, list) {
          for (final e in (list as List).cast<Map>()) {
            final id = '${e['id']}';
            db.execute('INSERT OR REPLACE INTO episode (id, show_id, season, number, title, remote_id, ext) VALUES (?,?,?,?,?,?,?)', [
              '$showId#$id',
              showId,
              int.tryParse('$season') ?? 1,
              int.tryParse('${e['episode_num']}') ?? 0,
              e['title'],
              id,
              e['container_extension'],
            ]);
          }
        });
      }
    } finally {
      c.close();
    }
    return sql('SELECT * FROM episode WHERE show_id = ? ORDER BY season, number', [showId]);
  }

  Future<Playable?> playChannel(String id) async {
    final r = item(id);
    if (r == null) return null;
    db.execute('INSERT OR REPLACE INTO watched (item_id, at) VALUES (?, ?)', [id, nowS()]);
    final sid = r['source_id'] as int;
    final String? url;
    if (_typeOf(sid) == 'portal') {
      url = await _portalLink(sid, r);
    } else {
      final x = await _urls(sid);
      url = r['url'] as String? ?? x?.live(r['remote_id'] as String);
    }
    return url == null ? null : Playable(url, true, (r['custom_name'] ?? r['title']) as String, itemId: id);
  }

  /// A past programme from its start. The address holds the password, so it is
  /// made here, used once and kept nowhere. It carries no item id: a programme
  /// has no resume point, and watching one is not a visit to the channel.
  Future<Playable?> playCatchup(String id, int start, int end, String title) async {
    final r = item(id);
    final remote = r?['remote_id'] as String?;
    if (r == null || remote == null || (r['catchup_days'] as int) <= 0) return null;
    final sourceId = r['source_id'] as int;
    final x = await _urls(sourceId);
    if (x == null) return null;
    final clock = sql('SELECT clock_s FROM source WHERE id = ?', [sourceId]).first['clock_s'] as int;
    final utc = DateTime.fromMillisecondsSinceEpoch(start * 1000, isUtc: true);
    return Playable(x.catchup(remote, utc, ((end - start) / 60).ceil(), offsetS: clock), false, title);
  }

  Future<Playable?> playMovie(String id) async {
    final r = item(id);
    if (r == null) return null;
    final x = await _urls(r['source_id'] as int);
    final url = r['url'] as String? ?? x?.movie(r['remote_id'] as String, (r['ext'] as String?) ?? 'mp4');
    return url == null ? null : Playable(url, false, r['title'] as String, itemId: id);
  }

  Future<Playable?> playEpisode(Row0 e) async {
    final show = item(e['show_id'] as String);
    if (show == null) return null;
    final x = await _urls(show['source_id'] as int);
    final url = e['url'] as String? ?? x?.episode(e['remote_id'] as String, (e['ext'] as String?) ?? 'mp4');
    return url == null ? null : Playable(url, false, '${show['title']} S${e['season']} E${e['number']}', itemId: e['id'] as String);
  }

  String? _typeOf(int sourceId) => sql('SELECT type FROM source WHERE id = ?', [sourceId]).firstOrNull?['type'] as String?;

  /// Made at play time and never stored, as an Xtream link is. Null when the
  /// portal gives no link, and the player then says the channel would not open.
  Future<String?> _portalLink(int sourceId, Row0 r) async {
    final host = sql('SELECT host FROM source WHERE id = ?', [sourceId]).firstOrNull?['host'] as String?;
    final remote = r['remote_id'] as String?;
    if (host == null || remote == null) return null;
    final c = _portals[sourceId] ??= PortalClient(address: host, mac: (await _secret(sourceId)) ?? '');
    try {
      return await c.linkFor(remote, r['ext'] as String?).timeout(const Duration(seconds: 25));
    } catch (_) {
      return null;
    }
  }

  Future<XtreamUrls?> _urls(int sourceId) async {
    final s = sql('SELECT type, host, username FROM source WHERE id = ?', [sourceId]).first;
    if (s['type'] != 'xtream' || s['host'] == null) return null;
    return XtreamUrls(base: (s['host'] as String).replaceAll(RegExp(r'/+$'), ''), user: s['username'] as String, password: (await _secret(sourceId)) ?? '');
  }

  /// Other feeds of the same channel, best quality first.
  List<Row0> feeds(String id) {
    final me = item(id);
    if (me == null) return const [];
    final rows = sql("SELECT id, name, quality FROM item i WHERE kind = 'live' AND source_id = ? AND feed = ? AND id <> ? AND $kidsSafe", [me['source_id'], me['feed'], id]);
    rows.sort((a, b) => qualityRank(b['quality'] as String?).compareTo(qualityRank(a['quality'] as String?)));
    return rows;
  }

  /// Records a choice or correction and refreshes whatever is on screen.
  void voteFeed(List<String> teamKeys, String itemId, int value) {
    scout.vote(teamKeys, itemId, value);
    notifyListeners();
  }

  void toggleStar(String id) {
    final on = sql('SELECT 1 FROM star WHERE item_id = ?', [id]).isNotEmpty;
    db.execute(on ? 'DELETE FROM star WHERE item_id = ?' : 'INSERT INTO star (item_id, at) VALUES (?, ${nowS()})', [id]);
    notifyListeners();
  }

  // CROSS JOIN keeps this to the saved rows. Left to itself SQLite walks the kind.
  List<Row0> starred(String kind) => sql('SELECT i.id, i.title, i.logo, max(s.at) AS at FROM star s CROSS JOIN item i ON i.id = s.item_id WHERE i.kind = ? AND $kidsSafe GROUP BY $oneTitle ORDER BY at DESC', [kind]);

  void saveResume(String id, int posMs, int lenMs) => db.execute('INSERT OR REPLACE INTO resume (item_id, pos_ms, len_ms, at) VALUES (?, ?, ?, ?)', [id, posMs, lenMs, nowS()]);
  int resumeAt(String id) => (sql('SELECT pos_ms FROM resume WHERE item_id = ?', [id]).firstOrNull?['pos_ms'] as int?) ?? 0;

  List<Row0> search(String text) {
    final terms = searchTerms(text);
    if (terms.isEmpty) return const [];
    return sql("SELECT i.id, i.kind, i.title, i.logo, min(f.rank) AS hit FROM find f JOIN item i ON i.id = f.ref WHERE find MATCH ? AND f.kind <> 'show' AND $kidsSafe GROUP BY $oneTitle ORDER BY hit LIMIT 60", [terms]);
  }

  /// Leagues with something happening now, checked often. All of today less
  /// often, and the week ahead rarely. The feed takes one date per request, and
  /// local dates keep a US evening game on today. [from] reads another day,
  /// one the user picked on Sports.
  Future<void> refreshScores({int days = 1, bool onlyActive = false, DateTime? from}) async {
    if (pref('sports_enabled') == '0') return;
    final now = from ?? DateTime.now();
    for (final (l, day) in openEarlierDays(DateTime.now())) {
      if (_closed) return;
      await _fetchDay(l, day);
    }
    final (list, soon) = scoreTurns(wantedLeagues(onlyActive ? _activeLeagues() : leagueList), now);
    for (var i = 0; i < days; i++) {
      final day = _dayOf(now.add(Duration(days: i)));
      // one client a day, its connections used again: a new one for each league was a handshake each
      http.Client? client;
      await askInOrder(list, (l) => _fetchDay(l, day, () => client ??= http.Client()), atOnce: _scoreRequests, stop: () => _closed, shown: i == 0 ? _nudge : null, soon: soon);
      client?.close();
      // Replies can land after the app has closed the store.
      if (_closed) return;
      _nudge();
    }
    if (days > 1) db.execute('DELETE FROM game WHERE COALESCE(end_at, start_at) < ?', [nowS() - 3 * 86400]);
  }

  static String _dayOf(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';

  /// Earlier days, up to three back, that still hold a game marked live, by
  /// league. The feed is otherwise asked about today onward only, so a game
  /// last seen mid-way, the last time Vesper was open, would never get its
  /// final score and would stay live.
  @visibleForTesting
  List<(League, String)> openEarlierDays(DateTime now) {
    final today = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
    final out = <(League, String)>{};
    for (final r in sql("SELECT league, start_at FROM game WHERE state = 'in' AND start_at < ? AND start_at > ?", [today, today - 3 * 86400])) {
      final l = leagueList.where((l) => l.name == r['league']).firstOrNull;
      if (l != null) out.add((l, _dayOf(DateTime.fromMillisecondsSinceEpoch((r['start_at'] as int) * 1000))));
    }
    return out.toList();
  }

  List<League> _activeLeagues() {
    final now = nowS();
    final names = {
      for (final r in sql("SELECT DISTINCT league FROM game WHERE state = 'in' OR (state = 'pre' AND start_at BETWEEN ? AND ?)", [now - 7200, now + 7200])) r['league'],
    };
    return leagueList.where((l) => names.contains(l.name)).toList();
  }

  // The scoreboard names its competition's logo before its games. Kept, so a
  // competition Vesper has no logo for shows the feed's beside its name.
  static final _feedLogo = RegExp(r'"logos"\s*:\s*\[\s*\{\s*"href"\s*:\s*"(https://a\.espncdn\.com/i/leaguelogos/[^"]+\.png)"');
  bool _feedLogosRead = false;

  void _noteLeagueLogo(String league, String body) {
    if (!_feedLogosRead) {
      _feedLogosRead = true;
      try {
        final j = jsonDecode(pref('sports.league_logos') ?? '{}');
        if (j is Map) feedLeagueLogos.addAll({for (final e in j.entries) '${e.key}': '${e.value}'});
      } on Object {
        // A spoiled list is simply refilled.
      }
    }
    final url = _feedLogo.firstMatch(body.length > 6000 ? body.substring(0, 6000) : body)?[1];
    if (url == null || feedLeagueLogos[league] == url) return;
    feedLeagueLogos[league] = url;
    setPref('sports.league_logos', jsonEncode(feedLeagueLogos));
  }

  Future<void> _fetchDay(League l, String day, [http.Client Function()? client]) async {
    try {
      final res = await espnScoreboard(l.path, l.sport, day, client: client?.call());
      if (res.statusCode != 200) return vlog.now('scores', '${l.name} scores answered ${res.statusCode}');
      final body = res.body;
      _noteLeagueLogo(l.name, body);
      final now = nowS();
      // A tournament reply is large enough to drop frames if it were read here.
      final rows = body.length < _parseAwayAt ? parseScoreboard(l, body, now) : await Isolate.run(() => parseScoreboard(l, body, now));
      _storeGames(rows);
    } catch (e) {
      vlog.now('scores', '${l.name} scores could not be read (${e.runtimeType}); the other leagues carry on'); // One league down leaves the others on screen.
    }
  }

  /// The way in for tests, which never reach the score feed.
  @visibleForTesting
  void storeGames(List<Map<String, Object?>> rows) => _storeGames(rows);

  void _storeGames(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return;
    final delay = scoreDelayS;
    if (delay <= 0 && _held.isEmpty) return _writeGames(rows);
    // What has not started holds no score, so a new start time needs no delay.
    _writeGames(rows.where((r) => r['state'] == 'pre').toList());
    final moving = rows.where((r) => r['state'] != 'pre').toList();
    if (moving.isNotEmpty) _held.add(nowS(), moving);
    releaseScores();
  }

  /// Applies score readings once they are as old as Delay scores asks. Everything
  /// that shows a score reads `game`, so holding the write back delays them all,
  /// alerts included.
  void releaseScores([int? now]) {
    if (_held.isEmpty) return;
    final ready = _held.release(now ?? nowS(), scoreDelayS);
    for (final rows in ready) {
      _writeGames(rows);
    }
    if (ready.isNotEmpty) _nudge();
  }

  /// Runs the live score refresh when Update live scores says it is time.
  void liveScoreTick(int now) {
    if (!liveScoresDue(_liveAt, now, liveEveryS)) return;
    _liveAt = now;
    final run = liveRefresh ?? () => refreshScores(onlyActive: true);
    unawaited(run());
  }

  /// Stands in for the refresh in tests, which never reach the score feed.
  @visibleForTesting
  Future<void> Function()? liveRefresh;

  void _writeGames(List<Map<String, Object?>> rows) => rows.isEmpty ? null : _filed(rows, gamesBefore(rows));
  void _filed(List<Map<String, Object?>> rows, Map<String, Row0?> was) => later.put(after: () => noticeGames(rows, was), (db) {
    final add = db.prepare('INSERT OR REPLACE INTO game (${gameColumns.join(', ')}) VALUES (${gameColumns.map((_) => '?').join(',')})');
    try {
      for (final r in rows) {
        add.execute([for (final c in gameColumns) r[c]]);
      } // a game put off or called off ('off') is on no board (the owner, 2026-12-22)
      db.execute("DELETE FROM game WHERE state = 'off'");
    } finally {
      add.close();
    }
  });

  List<Row0> games({String? league}) =>
      sql("SELECT * FROM game WHERE start_at < ${nowS() + 129600} AND ${league == null ? '1 = 1' : 'league = ?'} ORDER BY CASE state WHEN 'in' THEN 0 WHEN 'pre' THEN 1 ELSE 2 END, start_at LIMIT 120", [?league]);

  /// Channels carrying a game, by matching its networks to channel names.
  List<Row0> channelsForGame(Row0 g) {
    final nets = '${g['networks'] ?? ''}'.split(',').map((n) => norm(n)).where((n) => n.length > 1).toList();
    if (nets.isEmpty) return const [];
    return sql("SELECT id, title FROM item i WHERE kind = 'live' AND $kidsSafe AND feed IN (${nets.map((_) => '?').join(',')}) LIMIT 8", nets);
  }

  // Early builds offered a sample source, and it has no place in a real library.
  Future<void> _dropSample() async {
    final file = p.join(supportDir, 'demo', 'demo.m3u');
    try {
      for (final r in sql('SELECT id FROM source WHERE url = ?', [file])) {
        await forgetSource(r['id'] as int);
      }
      final dir = Directory(p.dirname(file));
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (e) {
      // Tried again at the next start.
      vlog.info('app', 'Could not remove the sample source: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer.cancel();
    for (final c in _portals.values) {
      c.close();
    }
    _quick.cancel();
    alertBook.dispose();
    later.close();
    db.close();
    super.dispose();
  }
}

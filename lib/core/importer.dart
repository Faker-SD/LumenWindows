import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

import 'brain/linker.dart';
import 'data/channel_data.dart' show groupKind;
import 'data/guide_data.dart' show rebuildGuideOffsets;
import 'data/guide_review.dart' show rebuildGuideHints;
import 'data/settings_data.dart' show plainErrorText, reachText;
import 'db.dart';
import 'guide_kind.dart';
import 'kids.dart';
import 'knobs.dart';
import 'library.dart';
import 'sources/failure.dart';
import 'sources/m3u_parser.dart';
import 'sources/normalize.dart';
import 'sources/portal_client.dart';
import 'sources/titles.dart';
import 'sources/tuner_client.dart';
import 'sources/xmltv_parser.dart';
import 'sources/xtream_client.dart';

final _sentDate = RegExp(r'\b(?:19|20)\d{2}\b');
final _episodeName = RegExp(r'^(.*?)[\s._-]*s(\d{1,2})\s*e(\d{1,3})', caseSensitive: false);

const _itemSql =
    'INSERT INTO item (id, source_id, kind, category_id, number, name, title, logo, guide_id, quality, feed, remote_id, ext, url, year, rating, plot, added_at, seen_at, title_key, hdr, lang, adult, no_guide) '
    'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET category_id = excluded.category_id, number = excluded.number, name = excluded.name, title = excluded.title, '
    'logo = excluded.logo, guide_id = CASE WHEN guide_how = \'manual\' THEN guide_id ELSE COALESCE(excluded.guide_id, guide_id) END, quality = excluded.quality, feed = excluded.feed, ext = excluded.ext, url = excluded.url, year = excluded.year, rating = excluded.rating, plot = COALESCE(excluded.plot, plot), seen_at = excluded.seen_at, title_key = excluded.title_key, hdr = excluded.hdr, lang = excluded.lang, adult = excluded.adult, no_guide = excluded.no_guide, added_at = CASE WHEN excluded.kind = \'series\' AND excluded.remote_id IS NOT NULL THEN excluded.added_at ELSE added_at END';

/// A list ready to file. Each row holds its group's remote id where the category
/// goes, because only the writer knows the real one.
typedef _Rows = ({List<(String, String?)> groups, List<List<Object?>> rows, List<(String, int)> catchup});

String? _text0(Object? v) {
  final t = v?.toString().trim();
  return t == null || t.isEmpty || t == 'null' ? null : t;
}

/// Some panels send a year or a release date alongside the name.
int? _sentYear(Map<dynamic, dynamic> x) => int.tryParse(_sentDate.firstMatch('${x['year'] ?? x['releaseDate'] ?? x['releasedate'] ?? ''}')?[0] ?? '');

List<Object?> _liveValues(int sid, int stamp, String id, Object? cat, int? number, String name, String? logo, String? guide, String? remote, String? url, String? ext, String? kindOfGroup) {
  final title = cleanName(name);
  return [id, sid, 'live', cat, number, name, title, logo, guide, qualityOf(name), norm(title), remote, ext, url, null, null, null, null, stamp, null, 0, null, adultItem(name, title) ? 1 : 0, noGuideIn(name, kindOfGroup) ? 1 : 0];
}

/// Turns provider rows into ours. The slow part of a big list, so it runs on as
/// many cores as the list deserves.
List<List<Object?>> _rowsOf(String kind, int sid, int stamp, Map<String, String?> groups, List<Map<String, dynamic>> list, int first) {
  final kinds = kind == 'live' ? {for (final e in groups.entries) e.key: groupKind(e.value ?? 'Other')} : const <String, String?>{};
  final out = <List<Object?>>[];
  var n = first;
  for (final x in list) {
    n++;
    final group = '${x['category_id']}';
    final name = '${x['name'] ?? ''}';
    switch (kind) {
      case 'live':
        final id = '${x['stream_id']}';
        out.add(_liveValues(sid, stamp, 's$sid:l$id', group, int.tryParse('${x['num']}') ?? n, name, _text0(x['stream_icon']), _text0(x['epg_channel_id']), id, null, null, kinds[group]));
      case 'movie':
        final id = '${x['stream_id']}';
        final t = readTitle(name, group: groups[group], year: _sentYear(x));
        out.add(['s$sid:m$id', sid, 'movie', group, null, name, t.label, _text0(x['stream_icon']), null, t.quality, null, id, _text0(x['container_extension']), null, t.year, double.tryParse('${x['rating']}'), null, int.tryParse('${x['added']}'), stamp, t.key, t.hdr ? 1 : 0, t.lang, adultItem(name, t.label) ? 1 : 0, 0]);
      default:
        final id = '${x['series_id']}';
        final t = readTitle(name, kind: 'series', group: groups[group], year: _sentYear(x));
        out.add(['s$sid:t$id', sid, 'series', group, null, name, t.label, _text0(x['cover']), null, t.quality, null, id, null, null, t.year, double.tryParse('${x['rating']}'), _text0(x['plot']), int.tryParse('${x['last_modified']}'), stamp, t.key, t.hdr ? 1 : 0, t.lang, adultItem(name, t.label) ? 1 : 0, 0]);
    }
  }
  return out;
}

Future<List<List<Object?>>> _rowsAway(String kind, int sid, int stamp, Map<String, String?> groups, List<Map<String, dynamic>> part, int first) => Isolate.run(() => _rowsOf(kind, sid, stamp, groups, part, first));

const _sliceRows = 15000;

Future<List<List<Object?>>> _rowsSpread(String kind, int sid, int stamp, Map<String, String?> groups, List<Map<String, dynamic>> list) async {
  final parts = (list.length / _sliceRows).ceil().clamp(1, (Platform.numberOfProcessors - 2).clamp(1, 12));
  if (parts == 1) return _rowsOf(kind, sid, stamp, groups, list, 0);
  final size = (list.length / parts).ceil();
  final done = await Future.wait([for (var at = 0; at < list.length; at += size) _rowsAway(kind, sid, stamp, groups, list.sublist(at, min(at + size, list.length)), at)]);
  return done.expand((r) => r).toList(growable: false);
}

/// Fetches and reads one list on its own isolate, so a slow provider and a busy
/// writer never hold each other up. The result arrives without being copied.
Future<_Rows> _listAway(ImportJob job, int stamp, String kind) => Isolate.run(() async {
  netAgent = job.agent;
  final c = XtreamClient(base: job.host!, user: job.username!, password: job.password!);
  try {
    final groups = await switch (kind) {
      'live' => c.liveCategories(),
      'movie' => c.vodCategories(),
      _ => c.seriesCategories(),
    };
    final list = await switch (kind) {
      'live' => c.liveStreams(),
      'movie' => c.vodStreams(),
      _ => c.seriesList(),
    };
    final named = {for (final g in groups) '${g['category_id']}': _text0(g['category_name'])};
    return (
      groups: named.entries.map((e) => (e.key, e.value)).toList(),
      rows: await _rowsSpread(kind, job.sourceId, stamp, named, list),
      catchup: kind != 'live' ? const <(String, int)>[] : [
        for (final x in list)
          if ('${x['tv_archive']}' == '1' && (int.tryParse('${x['tv_archive_duration']}') ?? 0) > 0) ('s${job.sourceId}:l${x['stream_id']}', int.parse('${x['tv_archive_duration']}')),
      ],
    );
  } finally {
    c.close();
  }
});

/// The guides run on their own isolate with their own connection. They touch
/// other tables, so they only ever wait for a moment on the rows being filed.
Future<void> _guidesAway(ImportJob job, SendPort progress) => Isolate.run(() async {
  netAgent = job.agent;
  final db = _openWriter(job.dbPath);
  try {
    final run = _Run(db, job, (e) => progress.send(e.count));
    await run.xtreamGuides();
  } finally {
    db.close();
  }
});

// Waits out the other writer, keeps the indexes in memory while a big list lands,
// and saves the disk work for gaps rather than after every chunk.
Database _openWriter(String path) {
  final db = openDb(path, profile: false);
  db.execute('PRAGMA busy_timeout = 120000; PRAGMA cache_size = -300000; PRAGMA wal_autocheckpoint = 25000;');
  return db;
}

List<TitleFacts> _titlesOf(List<(String, String?)> part) => [for (final (name, group) in part) readTitle(name, group: group)];

Future<List<TitleFacts>> _titlesAway(List<(String, String?)> part) => Isolate.run(() => _titlesOf(part));

Future<List<TitleFacts>> _titlesSpread(List<(String, String?)> all) async {
  final parts = (all.length / _sliceRows).ceil().clamp(1, (Platform.numberOfProcessors - 2).clamp(1, 12));
  if (parts == 1) return _titlesOf(all);
  final size = (all.length / parts).ceil();
  final done = await Future.wait([for (var at = 0; at < all.length; at += size) _titlesAway(all.sublist(at, min(at + size, all.length)))]);
  return done.expand((t) => t).toList(growable: false);
}

// A slow list that keeps arriving may take as long as it needs.
const _firstByte = Duration(minutes: 3);
const _stalled = Duration(seconds: 60);

/// How far back programmes are kept.
const _guideKeepS = 86400;

class ImportJob {
  ImportJob({required this.dbPath, required this.sourceId, required this.type, this.host, this.username, this.password, this.url, this.guideOnly = false, this.agent});
  final String dbPath;
  final int sourceId;
  final String type;
  final String? host;
  final String? username;
  final String? password;
  final String? url;

  /// Fetch the guides and leave channels alone.
  final bool guideOnly;

  /// The user agent from Settings. This isolate cannot read the app's copy.
  final String? agent;
}

class ImportEvent {
  const ImportEvent(this.stage, {this.count = 0, this.finished = false, this.error});
  final String stage;
  final int count;
  final bool finished;
  final String? error;
}

/// Runs on its own isolate. Each stage commits as soon as it lands, so channels
/// are browsable while movies, shows and the guide are still arriving.
Stream<ImportEvent> runImport(ImportJob job) {
  final out = StreamController<ImportEvent>();
  final port = ReceivePort();
  port.listen((m) {
    final e = m as ImportEvent;
    out.add(e);
    if (e.finished) {
      port.close();
      out.close();
    }
  });
  Isolate.spawn(_main, (port.sendPort, job));
  return out.stream;
}

/// Network errors quote the URL, and an Xtream URL holds the password, so only
/// our own failure messages keep their text. Everything else is reduced to its type.
String safeImportError(Object e) => e is XtreamAuthFailure || e is XtreamRequestFailure || e is SourceFailure ? '$e' : plainErrorText('${e.runtimeType}: $e');

Future<void> _main((SendPort, ImportJob) args) async {
  final (send, job) = args;
  netAgent = job.agent;
  final db = _openWriter(job.dbPath);
  var last = const ImportEvent('Ready', finished: true);
  try {
    final run = _Run(db, job, send.send);
    if (job.guideOnly) {
      await run.guidesOnly();
    } else {
      switch (job.type) {
        case 'xtream':
          await run.xtream();
        case 'portal':
          await run.portal();
        case 'tuner':
          await run.tuner();
        default:
          await run.m3u();
      }
      send.send(const ImportEvent('Finishing guide and search'));
      db.execute('UPDATE source SET synced_at = ?, last_error = ? WHERE id = ?', [nowS(), run.trouble, job.sourceId]);
      run.index();
    }
    run.finishGuides();
    // Here, so the disk work never lands on the screens' next small write.
    db.execute('PRAGMA wal_checkpoint(PASSIVE)');
    if (run.trouble != null) last = ImportEvent('Ready', finished: true, error: run.trouble);
  } catch (e) {
    final safe = reachText(safeImportError(e), job.host ?? job.url);
    db.execute('UPDATE source SET last_error = ? WHERE id = ?', [safe, job.sourceId]);
    last = ImportEvent('Failed', finished: true, error: safe);
  } finally {
    db.close();
  }
  send.send(last);
}

class _Run {
  _Run(this.db, this.job, this.emit);
  final Database db;
  final ImportJob job;
  final void Function(ImportEvent) emit;
  final stamp = nowS();
  late final int sid = job.sourceId;
  final _shows = <String, TitleFacts>{};

  /// The first part that failed, when the rest of the source came through.
  String? trouble;

  final _waiting = {'channels', 'movies', 'series'};
  var _guideRows = 0;
  final _again = <(String, Future<void> Function())>[];

  // Each part stands alone, so slow series never cost anyone their guide. One
  // that fails goes again by itself once the others are done, in case the
  // provider minded them running together.
  Future<void> _part(String what, Future<void> Function() load) async {
    try {
      await load();
    } catch (_) {
      _again.add((what, load));
    }
  }

  void _say() {
    final left = _waiting.toList();
    if (left.isEmpty) return emit(ImportEvent('Loading guide', count: _guideRows));
    final last = left.removeLast();
    emit(ImportEvent('Loading ${left.isEmpty ? last : '${left.join(', ')} and $last'}'));
  }

  int _cat(String kind, String name, int pos, [String? remote]) => db.select(
    'INSERT INTO category (source_id, kind, name, pos, remote_id) VALUES (?, ?, ?, ?, ?) '
    'ON CONFLICT(source_id, kind, name) DO UPDATE SET pos = excluded.pos, remote_id = excluded.remote_id RETURNING id',
    [sid, kind, name, pos, remote],
  ).first['id'] as int;

  /// One transaction per batch: far faster than per-row commits.
  void _batch(void Function(PreparedStatement) fill) {
    final s = db.prepare(_itemSql);
    db.execute('BEGIN IMMEDIATE');
    try {
      fill(s);
      // In the same transaction, so a Kids profile never sees a row unmarked.
      markAdultGroups(db, sourceId: sid);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      s.close();
    }
  }

  void _sweep(String kind) => db.execute('DELETE FROM item WHERE source_id = ? AND kind = ? AND seen_at < ?', [sid, kind, stamp]);

  void _liveRow(PreparedStatement s, String id, int? cat, int? number, String name, String? logo, String? guide, String? remote, String? url, {String? ext, String? group}) {
    s.execute(_liveValues(sid, stamp, id, cat, number, name, logo, guide, remote, url, ext, group == null ? null : _kindOf.putIfAbsent(group, () => groupKind(group))));
  }

  final _kindOf = <String, String?>{};

  /// Puts a finished list in the table in one go.
  void _file(String kind, _Rows got) {
    final ids = <String, int>{};
    final s = db.prepare(_itemSql);
    db.execute('BEGIN IMMEDIATE');
    try {
      var i = 0;
      for (final (remote, name) in got.groups) {
        ids[remote] = _cat(kind, name ?? 'Other', i++, remote);
      }
      for (final row in got.rows) {
        row[3] = ids[row[3]];
        s.execute(row);
      }
      markAdultGroups(db, sourceId: sid);
      _sweep(kind);
      if (kind == 'live') _catchup(got.catchup);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      s.close();
    }
  }

  Future<void> _load(String what, String kind) async {
    final got = await _listAway(job, stamp, kind);
    _file(kind, got);
    _waiting.remove(what);
    _say();
  }

  Future<void> xtream() async {
    final c = XtreamClient(base: job.host!, user: job.username!, password: job.password!);
    try {
      emit(const ImportEvent('Signing in'));
      final account = await c.login();
      // A limit set by hand stays. This fills in an account added before it was kept.
      final most = int.tryParse('${(account['user_info'] as Map?)?['max_connections']}');
      db.execute('UPDATE source SET clock_s = ?, stream_limit = COALESCE(stream_limit, ?) WHERE id = ?', [serverClockS(account), most != null && most > 0 ? most : null, sid]);
    } finally {
      c.close();
    }
    // Everything at once: the wait is the longest list, not all of them added up.
    _say();
    final count = ReceivePort();
    count.listen((n) {
      _guideRows = n as int;
      if (_waiting.isEmpty) _say();
    });
    await Future.wait([
      _part('Channels', () => _load('channels', 'live')),
      _part('Movies', () => _load('movies', 'movie')),
      _part('Series', () => _load('series', 'series')),
      _guidesAway(job, count.sendPort),
    ]);
    for (final (what, load) in _again) {
      try {
        await load();
      } catch (e) {
        trouble ??= partFailed(what, safeImportError(e));
        _waiting.clear();
      }
    }
    count.close();
    settleTitles(db);
    if (db.select('SELECT guide_error FROM source WHERE id = ?', [sid]).firstOrNull?['guide_error'] != null) await xtreamGuides();
  }

  Future<void> xtreamGuides() async {
    final c = XtreamClient(base: job.host!, user: job.username!, password: job.password!);
    try {
      await _ownGuides([c.xmltvUrl()]);
    } finally {
      c.close();
    }
    await _addedGuides();
  }

  // Live channels only for now. Stream links are made at play time, and a
  // channel's command is stored only when it can't hold a token.
  Future<void> portal() async {
    final mac = job.password!;
    final c = PortalClient(address: job.host!, mac: mac);
    try {
      emit(const ImportEvent('Signing in'));
      await c.signIn();
      emit(const ImportEvent('Loading channels'));
      final genres = await c.genres();
      final list = await c.channels();
      final cats = <String, int>{};
      var i = 0;
      genres.forEach((id, name) => cats[id] = _cat('live', name, i++, id));
      final named = genres;
      var n = 0;
      _batch((s) {
        for (final x in list) {
          n++;
          _liveRow(s, 's$sid:l${x.id}', cats[x.genre], x.number ?? n, x.name, x.logo, x.guideId, x.id, null, ext: keepableCommand(x.command, mac), group: named[x.genre]);
        }
      });
      _sweep('live');
      emit(ImportEvent('Channels ready', count: n));
    } finally {
      c.close();
    }
    await _addedGuides();
  }

  // Tuners carry no guide, so the added ones are the only guide they have.
  Future<void> tuner() async {
    final c = TunerClient(address: job.host!);
    try {
      emit(const ImportEvent('Loading channels'));
      final list = await c.lineup();
      if (list.isEmpty) throw const SourceFailure(tunerEmpty);
      final cat = _cat('live', 'Antenna', 0);
      var n = 0;
      _batch((s) {
        for (final x in list) {
          n++;
          _liveRow(s, 's$sid:l${x.number.isEmpty ? shortHash(x.url) : x.number}', cat, int.tryParse(x.number) ?? n, x.name, null, null, null, x.url, group: 'Antenna');
        }
      });
      _sweep('live');
      emit(ImportEvent('Channels ready', count: n));
    } finally {
      c.close();
    }
    await _addedGuides();
  }

  // Only a provider's word for how far back it keeps a channel. The address is
  // built when something plays, so it never lands here.
  void _catchup(List<(String, int)> kept) {
    final set = db.prepare('UPDATE item SET catchup_days = ? WHERE id = ?');
    try {
      db.execute('UPDATE item SET catchup_days = 0 WHERE source_id = ? AND catchup_days <> 0', [sid]);
      for (final (id, days) in kept) {
        set.execute([days, id]);
      }
    } finally {
      set.close();
    }
  }

  Future<void> m3u() async {
    emit(const ImportEvent('Loading playlist'));
    final url = job.url!;
    final String text;
    if (url.startsWith('http')) {
      final client = http.Client();
      try {
        final res = await client.send(http.Request('GET', Uri.parse(url))..headers.addAll(agentHeaders())).timeout(_firstByte);
        if (res.statusCode != 200) throw SourceFailure(replyProblem(res.statusCode, headers: res.headers, login: false));
        text = await res.stream.timeout(_stalled).transform(const Utf8Decoder(allowMalformed: true)).join();
      } finally {
        client.close();
      }
    } else {
      text = await File(url).readAsString();
    }
    final list = parseM3u(text);
    final titles = (await _titlesSpread([for (final e in list.entries) if (e.kind == 'vod') (e.name, e.group)])).iterator;
    final cats = <String, int>{};
    int cat(String kind, String? name) => cats.putIfAbsent('$kind/$name', () => _cat(kind, name ?? 'Other', cats.length));
    var live = 0;
    final used = <String, int>{};
    _batch((s) {
      for (final e in list.entries) {
        // Name and guide id stay stable when a provider rotates its stream URLs.
        final base = '${e.tvgId}|${e.name}';
        final repeat = used[base] = (used[base] ?? 0) + 1;
        final key = shortHash(repeat == 1 ? base : '$base#$repeat');
        switch (e.kind) {
          case 'vod':
            titles.moveNext();
            final t = titles.current;
            s.execute(['s$sid:m$key', sid, 'movie', cat('movie', e.group), null, e.name, t.label, e.logo, null, t.quality, null, null, null, e.url, t.year, null, null, stamp, stamp, t.key, t.hdr ? 1 : 0, t.lang, adultItem(e.name, t.label) ? 1 : 0, 0]);
          case 'series':
            _episode(s, e, cat('series', e.group));
          default:
            live++;
            _liveRow(s, 's$sid:l$key', cat('live', e.group), e.number ?? live, e.name, e.logo, e.tvgId, null, e.url, group: e.group ?? 'Other');
        }
      }
    });
    for (final k in ['live', 'movie', 'series']) {
      _sweep(k);
    }
    settleTitles(db);
    emit(ImportEvent('Channels ready', count: live));
    await _ownGuides(list.guideUrls);
    await _addedGuides();
  }

  // What the source itself names, unless the user turned that off. The links
  // here can hold a login, so they stay in memory and only their results are kept.
  Future<void> _ownGuides(List<String> urls) async {
    final on = (db.select('SELECT guide_own FROM source WHERE id = ?', [sid]).firstOrNull?['guide_own'] as int?) != 0;
    if (!on || urls.isEmpty) return;
    var total = 0;
    String? failed;
    for (final url in urls) {
      emit(const ImportEvent('Loading guide'));
      final (n, error) = await _guide(url);
      total += n;
      failed ??= error;
    }
    db.execute('UPDATE source SET guide_count = ?, guide_error = ? WHERE id = ?', [total, failed, sid]);
  }

  Future<void> _addedGuides() async {
    for (final r in db.select('SELECT id, url FROM source_guide WHERE source_id = ? ORDER BY id', [sid]).toList()) {
      emit(const ImportEvent('Loading guide'));
      final (n, error) = await _guide(r['url'] as String);
      if (error == null) {
        db.execute('UPDATE source_guide SET synced_at = ?, programmes = ?, last_error = NULL WHERE id = ?', [nowS(), n, r['id']]);
      } else {
        db.execute('UPDATE source_guide SET last_error = ? WHERE id = ?', [error, r['id']]);
      }
    }
  }

  /// Reloads the guides without touching a channel. A playlist names its guides
  /// on its first line, so only the start of it is read.
  Future<void> guidesOnly() async {
    switch (job.type) {
      case 'xtream':
        final c = XtreamClient(base: job.host!, user: job.username!, password: job.password!);
        try {
          await _ownGuides([c.xmltvUrl()]);
        } finally {
          c.close();
        }
      case 'm3u' || 'file':
        await _ownGuides(parseM3u(await _playlistHead(job.url!)).guideUrls);
    }
    await _addedGuides();
    indexShows();
  }

  Future<String> _playlistHead(String url) async {
    final out = <int>[];
    Future<void> take(Stream<List<int>> bytes) async {
      await for (final b in bytes) {
        out.addAll(b);
        if (out.length >= 65536) break;
      }
    }

    if (url.startsWith('http')) {
      final client = http.Client();
      try {
        await take((await client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(minutes: 1))).stream);
      } finally {
        client.close();
      }
    } else {
      await take(File(url).openRead(0, 65536));
    }
    return utf8.decode(out, allowMalformed: true);
  }

  /// What every run ends with: channels linked to the guide, when it last landed,
  /// the guide times, and the suggestions match review shows.
  void finishGuides() {
    linkGuide(db, sid);
    db.execute('DELETE FROM listing WHERE end_at < ?', [stamp - _guideKeepS]);
    db.execute('UPDATE source SET guide_at = ? WHERE id = ?', [nowS(), sid]);
    rebuildGuideOffsets(db);
    emit(const ImportEvent('Matching guide'));
    rebuildGuideHints(db);
  }

  PreparedStatement? _episodeRow;

  void _episode(PreparedStatement s, M3uEntry e, int cat) {
    final m = _episodeName.firstMatch(e.name);
    final show = (m?[1] ?? e.name).trim();
    final id = 's$sid:t${shortHash(norm(show))}';
    final t = _shows[id] ??= readTitle(show, kind: 'series', group: e.group);
    s.execute([id, sid, 'series', cat, null, show, t.label, e.logo, null, t.quality, null, null, null, null, t.year, null, null, stamp, stamp, t.key, t.hdr ? 1 : 0, t.lang, adultItem(show, t.label) ? 1 : 0, 0]);
    (_episodeRow ??= db.prepare('INSERT OR REPLACE INTO episode (id, show_id, season, number, title, url) VALUES (?, ?, ?, ?, ?, ?)')).execute([
      '$id#${m?[2] ?? 1}x${m?[3] ?? 1}', id, int.tryParse(m?[2] ?? '') ?? 1, int.tryParse(m?[3] ?? '') ?? 1, e.name, e.url,
    ]);
  }

  // The guide streams into the table in chunks, so a huge file costs little memory
  // and the screens keep updating while it lands. Each chunk writes in one short
  // step, so waiting on the network never holds the database. One bad guide never
  // stops the rest: it reports fixed words, because any raw error here could
  // quote a link that holds a password.
  Future<(int, String?)> _guide(String url) async {
    final Stream<List<int>> bytes;
    http.Client? client;
    if (url.startsWith('http')) {
      client = http.Client();
      try {
        final res = await client.send(http.Request('GET', Uri.parse(url))..headers.addAll(agentHeaders())).timeout(_firstByte);
        if (res.statusCode != 200) {
          client.close();
          return (0, replyProblem(res.statusCode, headers: res.headers, login: false));
        }
        bytes = res.stream.timeout(_stalled);
      } catch (e) {
        client.close();
        return (0, reachText(plainErrorText('${e.runtimeType}: $e'), url));
      }
    } else {
      if (!File(url).existsSync()) return (0, 'That file could not be opened. It may have moved.');
      bytes = File(url).openRead();
    }
    String? trouble;
    final horizon = stamp - _guideKeepS;
    final ins = db.prepare('INSERT OR REPLACE INTO listing (guide_id, start_at, end_at, title, blurb, kind) VALUES (?, ?, ?, ?, ?, ?)');
    final name = db.prepare('INSERT OR REPLACE INTO guide_name (name, guide_id) VALUES (?, ?)');
    final shows = <List<Object?>>[];
    final names = <List<Object?>>[];
    void flush() {
      db.execute('BEGIN IMMEDIATE');
      try {
        for (final r in names) {
          name.execute(r);
        }
        for (final r in shows) {
          ins.execute(r);
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
      names.clear();
      shows.clear();
    }

    var n = 0;
    var kinds = false;
    try {
      await parseXmltv(
        _text(bytes),
        onChannel: (c) {
          for (final x in c.names) {
            names.add([norm(x), c.id]);
          }
        },
        onProgramme: (p) {
          if (p.stop < horizon) return;
          final kind = programmeKind(p.category);
          kinds = kinds || kind != null;
          shows.add([p.channel, p.start, p.stop, p.title, p.description, kind]);
          if (++n % 25000 == 0) {
            flush();
            emit(ImportEvent('Loading guide', count: n));
          }
        },
      );
      flush();
    } catch (e) {
      flush();
      trouble = e is TimeoutException ? tooLongText : 'That guide could not be read.';
    } finally {
      ins.close();
      name.close();
      client?.close();
    }
    if (kinds) db.execute("INSERT OR REPLACE INTO pref (name, value) VALUES (?, '1')", [guideKindsPref]);
    return (n, trouble);
  }

  Stream<String> _text(Stream<List<int>> input) async* {
    final body = StreamController<List<int>>();
    final gz = Completer<bool>();
    final sub = input.listen(
      (b) {
        if (!gz.isCompleted) gz.complete(b.length > 1 && b[0] == 0x1f && b[1] == 0x8b);
        body.add(b);
      },
      onDone: () {
        if (!gz.isCompleted) gz.complete(false);
        body.close();
      },
      onError: body.addError,
    );
    final raw = await gz.future ? body.stream.transform(gzip.decoder) : body.stream;
    yield* raw.transform(const Utf8Decoder(allowMalformed: true));
    await sub.cancel();
  }

  void index() {
    db.execute('BEGIN');
    try {
      db.execute("DELETE FROM find WHERE ref LIKE 's$sid:%'");
      db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, COALESCE(custom_name, '') || ' ' || title || ' ' || name FROM item WHERE source_id = ?", [sid]);
      _showRows();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void indexShows() {
    db.execute('BEGIN');
    try {
      _showRows();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _showRows() {
    db.execute("DELETE FROM find WHERE kind = 'show'");
    db.execute("INSERT INTO find (kind, ref, text) SELECT DISTINCT 'show', title, title FROM listing NOT INDEXED WHERE end_at > ?", [stamp]);
  }
}

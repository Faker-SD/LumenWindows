import '../db.dart';
import '../kids.dart';
import '../library.dart';
import '../store.dart';
import 'channel_data.dart';
import 'sports_data.dart';
import 'channel_game_data.dart';
import 'look_data.dart' show LookData, providerVodPaths;

/// Home sections in their default order. Spotlight always stays on top.
const homeSections = {
  'spotlight': 'Spotlight',
  'continue': 'Continue watching',
  'sports': 'Live sports',
  'clips': 'Recordings',
  'guide': 'Your guide',
  'starred': 'Starred channels',
  'now': 'On now',
  'movies': 'Recently added movies',
  'series': 'Recently updated series',
};

/// What each section holds, for Customize Home.
const homeNotes = {
  'spotlight': 'A few things worth watching, at the top.',
  'continue': 'What you started, and the channels you were on.',
  'sports': 'Games on now and starting soon.',
  'clips': 'What is recording, coming up or ready to watch.',
  'guide': 'What is on your usual channels.',
  'starred': 'What is on each channel you starred.',
  'now': 'Everything airing right now.',
  'movies': 'The newest movies from your sources.',
  'series': 'Series your sources changed most recently.',
};

/// The shortcuts along the top of Home: label and where each one goes.
const homeActions = {
  'guide': ('Guide', '/guide'),
  'live': ('Live', '/live'),
  'movies': ('Movies', '/movies'),
  'series': ('Series', '/series'),
  'sports': ('Sports', '/sports'),
  'multi': ('Multi', '/multiview'),
  'saved': ('Saved', '/saved'),
  'clips': ('Recordings', '/recordings'),
};

const _homeActionsPref = 'home.actions_off';
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Home's heading, such as "Saturday afternoon".
String greetingFor(DateTime t) {
  final part = switch (t.hour) {
    >= 5 && < 12 => 'morning',
    >= 12 && < 17 => 'afternoon',
    >= 17 && < 21 => 'evening',
    _ => 'night',
  };
  return '${_days[t.weekday - 1]} $part';
}

class HomeSection {
  HomeSection(this.id, this.on);
  final String id;
  bool on;
  String get label => homeSections[id]!;
}

/// One page of the Spotlight. [kind] is game, channel, movie or series.
class Slide {
  const Slide(this.kind, this.row);
  final String kind;
  final Row0 row;
  String get key => '$kind:${row['id']}';
}

/// One tile in Continue watching. [kind] is live, movie or episode.
class ContinueItem {
  ContinueItem(this.kind, this.row, this.at, {required this.title, this.subtitle, this.progress});
  final String kind;
  final Row0 row;
  final int at;
  final String title;
  final String? subtitle;
  final double? progress;
}

/// Rows that are costly on a big account, kept for a short while because
/// Home rebuilds every time the store notifies.
class HomeShelves {
  HomeShelves(this.guide, this.movies, this.series, this.slides);
  final List<Row0> guide;
  final List<Row0> movies;
  final List<Row0> series;
  final List<Slide> slides;
}

class _Kept {
  _Kept(this.shelves, this.key, this.at);
  final HomeShelves shelves;
  final String key;
  final int at;
}

final _kept = Expando<_Kept>();

const _keepS = 45;
const _keepWhileImportingS = 6;
const _finishedAt = 0.95;
const _slideCount = 12;

const _spotOffPref = 'home.spotlight_off';

/// What the Spotlight can show, each turned on or off from its edit key.
const spotlightKinds = {'game': 'Live games', 'channel': 'Channels on now', 'movie': 'Recent movies', 'series': 'Recent series'};

String _shown(String kind) => "i.kind = '$kind' AND i.hidden = 0 AND (i.category_id IS NULL OR i.category_id NOT IN (SELECT id FROM category WHERE hidden = 1)) AND $kidsSafe";

bool _hasArt(Row0 r) => '${r['logo'] ?? ''}'.startsWith('http');

String _minutesLeft(int posMs, int lenMs) {
  final m = ((lenMs - posMs) / 60000).ceil();
  return m < 60 ? '$m min left' : '${m ~/ 60} hr ${m % 60} min left';
}

extension HomeData on Store {
  List<HomeSection> homeLayout() {
    final out = <HomeSection>[];
    final seen = <String>{};
    for (final part in (pref('home.sections') ?? '').split(',')) {
      final off = part.startsWith('-');
      final id = off ? part.substring(1) : part;
      if (homeSections.containsKey(id) && seen.add(id)) out.add(HomeSection(id, !off));
    }
    // A section added in a later version appears even in a saved layout.
    for (final id in homeSections.keys) {
      if (seen.add(id)) out.add(HomeSection(id, true));
    }
    out.insert(0, out.removeAt(out.indexWhere((s) => s.id == 'spotlight')));
    return out;
  }

  void saveHomeLayout(List<HomeSection> list) => setPref('home.sections', list.map((s) => s.on ? s.id : '-${s.id}').join(','));

  void resetHomeLayout() {
    setPref('home.sections', '');
    setPref(_homeActionsPref, '');
  }

  /// The shortcuts left showing, in their usual order.
  List<String> shownActions() {
    final off = (pref(_homeActionsPref) ?? '').split(',').toSet();
    // Movies and Series stay away while their setting is off.
    return homeActions.keys.where((id) => !off.contains(id) && (showProviderVod || !providerVodPaths.contains(homeActions[id]!.$2))).toList();
  }

  void showAction(String id, bool on) {
    final off = (pref(_homeActionsPref) ?? '').split(',').where((p) => p.isNotEmpty).toSet();
    on ? off.remove(id) : off.add(id);
    setPref(_homeActionsPref, off.join(','));
  }

  bool get hasRecordings => sql('SELECT 1 FROM capture LIMIT 1').isNotEmpty;

  /// Newest first, one row per title. Series use the provider's last-updated
  /// time for [added_at].
  List<Row0> recentMedia(String kind, {int limit = 24}) => sql(
    "SELECT i.id, i.kind, i.title, $tileColumns, i.rating, i.plot FROM item i WHERE ${_shown(kind)} AND ${firstCopy('added_at')} ORDER BY i.added_at DESC NULLS LAST, i.title COLLATE NOCASE LIMIT ?",
    [limit],
  );

  List<Row0> starredChannels({int limit = 24}) => channelRows([
    for (final r in sql('SELECT i.id FROM star s CROSS JOIN item i ON i.id = s.item_id WHERE $liveVisible ORDER BY s.at DESC LIMIT ?', [limit])) r['id'] as String,
  ]);

  /// The kinds the Spotlight leaves out.
  Set<String> get spotlightOff => (pref(_spotOffPref) ?? '').split(',').where((x) => x.isNotEmpty).toSet();
  void setSpotlightShows(String kind, bool on) {
    final off = spotlightOff;
    on ? off.remove(kind) : off.add(kind);
    // One kind always stays, so the Spotlight and its edit key never vanish.
    if (off.length >= spotlightKinds.length) return;
    setPref(_spotOffPref, off.join(','));
    freshenShelves();
  }
  List<Slide> _slides(List<Row0> on, List<Row0> movies, List<Row0> series, List<Row0> games) {
    final off = spotlightOff;
    final lanes = [
      [for (final g in games) Slide('game', g)],
      [for (final c in on.take(3)) Slide('channel', c)],
      [for (final m in movies.where(_hasArt).take(4)) Slide('movie', m)],
      [for (final m in series.where(_hasArt).take(2)) Slide('series', m)],
    ].where((l) => l.isEmpty || !off.contains(l.first.kind)).toList();
    final out = <Slide>[];
    for (var i = 0; out.length < _slideCount && lanes.any((l) => i < l.length); i++) {
      for (final lane in lanes) {
        if (i < lane.length && out.length < _slideCount) out.add(lane[i]);
      }
    }
    return out;
  }

  /// Costly rows, rebuilt on a timer or when an import starts, ends or moves on.
  HomeShelves shelves() {
    final sig = sql('SELECT count(*) n, coalesce(max(synced_at), 0) t FROM source').first;
    final vod = showProviderVod;
    final key = '${stage == null}|${sig['n']}|${sig['t']}|$vod';
    final now = nowS();
    final have = _kept[this];
    if (have != null && have.key == key && now - have.at < (stage == null ? _keepS : _keepWhileImportingS)) return have.shelves;
    final on = onNow(limit: 12);
    final movies = vod ? recentMedia('movie') : <Row0>[];
    final series = vod ? recentMedia('series') : <Row0>[];
    // As Sports has them: followed teams first, then favourite sports; none that are over.
    final live = board().live.take(_slideCount).toList();
    final shelves = HomeShelves(on, movies, series, _slides(on, movies, series, live));
    _kept[this] = _Kept(shelves, key, now);
    return shelves;
  }

  /// Forgets the kept rows, so a return to Home shows anything hidden or changed.
  void freshenShelves() => _kept[this] = null;

  List<ContinueItem> continueWatching({int limit = 14}) {
    final now = nowS();
    final out = <ContinueItem>[];
    final recent = {for (final r in sql('SELECT i.id, w.at FROM watched w CROSS JOIN item i ON i.id = w.item_id WHERE $liveVisible ORDER BY w.at DESC LIMIT ?', [limit])) r['id'] as String: r['at'] as int};
    final feeds = <Object?>{};
    for (final c in channelRows(recent.keys.toList())) {
      if (!feeds.add(c['feed'] ?? c['id'])) continue;
      // A channel named for a game that is over has nothing left to come back to.
      final named = '${c['now_title'] ?? ''} ${c['title']}';
      if (namedDayGone(named) || gameOver(gameNamed(named))) continue;
      final start = c['now_start'] as int?;
      final end = c['now_end'] as int?;
      out.add(ContinueItem('live', c, recent[c['id']] ?? 0, title: '${c['now_title'] ?? c['title']}', subtitle: c['now_title'] == null ? 'Live channel' : '${c['title']}', progress: start == null || end == null || end <= start ? null : (now - start) / (end - start)));
    }
    const unfinished = '(r.len_ms IS NULL OR r.len_ms = 0 OR r.pos_ms < r.len_ms * ?)';
    for (final m in sql("SELECT i.id, i.title, i.logo, r.pos_ms, r.len_ms, max(r.at) AS at FROM resume r CROSS JOIN item i ON i.id = r.item_id WHERE i.kind = 'movie' AND i.hidden = 0 AND $kidsSafe AND $unfinished GROUP BY $oneTitle ORDER BY at DESC LIMIT ?", [_finishedAt, limit])) {
      final len = m['len_ms'] as int?;
      out.add(ContinueItem('movie', m, m['at'] as int, title: '${m['title']}', subtitle: len == null || len == 0 ? 'Movie' : _minutesLeft(m['pos_ms'] as int, len), progress: len == null || len == 0 ? null : (m['pos_ms'] as int) / len));
    }
    for (final e in sql("SELECT e.*, s.title AS show_title, s.logo AS show_logo, r.pos_ms, r.len_ms, max(r.at) AS at FROM resume r CROSS JOIN episode e ON e.id = r.item_id CROSS JOIN item s ON s.id = e.show_id WHERE s.hidden = 0 AND ${kidsSafeAs('s')} AND $unfinished GROUP BY COALESCE(s.title_key, s.id) ORDER BY at DESC LIMIT ?", [_finishedAt, limit])) {
      final len = e['len_ms'] as int?;
      out.add(ContinueItem('episode', e, e['at'] as int, title: '${e['show_title']}', subtitle: 'S${e['season']} E${e['number']}', progress: len == null || len == 0 ? null : (e['pos_ms'] as int) / len));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out.take(limit).toList();
  }

  /// A stream for the muted preview. A preview is not watching, so a channel's
  /// place in Continue watching is put back the way it was.
  Future<Playable?> previewOf(Slide s) async {
    final id = s.row['id'] as String;
    if (s.kind == 'movie') return playMovie(id);
    if (s.kind != 'channel') return null;
    final before = sql('SELECT at FROM watched WHERE item_id = ?', [id]).firstOrNull?['at'];
    final p = await playChannel(id);
    if (before == null) {
      db.execute('DELETE FROM watched WHERE item_id = ?', [id]);
    } else {
      db.execute('UPDATE watched SET at = ? WHERE item_id = ?', [before, id]);
    }
    return p;
  }
}

extension ContinueForget on Store {
  /// Takes [t] out of Continue watching, with every copy behind it: a channel's
  /// other copies of the same feed, a film's other versions, a show's every
  /// episode. Returns what puts it all back, for Undo. A channel also leaves
  /// Recently watched, which is the same list.
  void Function() forgetContinue(ContinueItem t) {
    final id = t.row['id'] as String;
    final (String table, String ids, List<Object?> args) = switch (t.kind) {
      'live' => ('watched', 'SELECT id FROM item WHERE id = ? OR (source_id = ? AND feed IS NOT NULL AND feed = ?)', [id, t.row['source_id'], t.row['feed']]),
      'movie' => ('resume', "SELECT id FROM item WHERE kind = 'movie' AND COALESCE(title_key, id) = COALESCE((SELECT title_key FROM item WHERE id = ?), ?)", [id, id]),
      _ => ('resume', 'SELECT id FROM episode WHERE show_id IN (SELECT id FROM item WHERE COALESCE(title_key, id) = COALESCE((SELECT title_key FROM item WHERE id = ?), ?))', [t.row['show_id'], t.row['show_id']]),
    };
    final kept = sql('SELECT * FROM $table WHERE item_id IN ($ids)', args);
    db.execute('DELETE FROM $table WHERE item_id IN ($ids)', args);
    changed();
    return () {
      for (final r in kept) {
        final cols = r.keys.toList();
        db.execute('INSERT OR REPLACE INTO $table (${cols.join(', ')}) VALUES (${cols.map((_) => '?').join(', ')})', [for (final c in cols) r[c]]);
      }
      changed();
    };
  }
}

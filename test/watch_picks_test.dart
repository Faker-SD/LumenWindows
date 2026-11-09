import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_picks.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/data/watch_picks_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

const _day = 86400000;
final _now = DateTime.utc(2026, 11, 5).millisecondsSinceEpoch;

MetaPreview _t(String id, List<String> genres, {String type = 'movie', String? year}) => MetaPreview(id: id, type: type, name: 'Title $id', genres: genres, releaseInfo: year);

PickSignal _s(MetaPreview m, PickEngagement e, {int daysAgo = 0}) => PickSignal(title: m, at: _now - daysAgo * _day, engagement: e);

List<String> _ids(List<MetaPreview> l) => [for (final m in l) m.id];

void main() {
  group('taste', () {
    test('a title from two weeks ago counts half as much as one from today', () {
      final taste = tasteOf([_s(_t('a', ['Drama']), PickEngagement.finished), _s(_t('b', ['Comedy']), PickEngagement.finished, daysAgo: 14)], _now);
      expect(taste['comedy']! / taste['drama']!, closeTo(0.5, 0.001));
    });

    test('finishing counts more than half watching, then saving, then starting', () {
      final taste = tasteOf([
        _s(_t('a', ['Drama']), PickEngagement.finished),
        _s(_t('b', ['Comedy']), PickEngagement.half),
        _s(_t('c', ['Horror']), PickEngagement.saved),
        _s(_t('d', ['Western']), PickEngagement.started),
      ], _now);
      expect(taste['drama']! > taste['comedy']!, isTrue);
      expect(taste['comedy']! > taste['horror']!, isTrue);
      expect(taste['horror']! > taste['western']!, isTrue);
    });

    test('genre names are matched however an addon spells them', () {
      expect(genreKey('Sci-Fi'), genreKey('Science Fiction'));
      expect(genreKey('Action & Adventure'), genreKey('action and adventure'));
    });

    test('affinity is the cosine of the genres against the taste', () {
      final taste = {'drama': 2.0};
      expect(genreAffinity(['Drama'], taste), closeTo(1, 0.001));
      expect(genreAffinity(['Comedy'], taste), 0);
      expect(genreAffinity(['Drama', 'Comedy'], taste), closeTo(0.707, 0.001));
      expect(genreAffinity(const [], taste), 0);
    });
  });

  group('top picks', () {
    test('titles of the genres you watch rank first, and what you watched, started or saved is left out', () {
      final input = PickInput(
        nowMs: _now,
        signals: [
          _s(_t('w1', ['Thriller']), PickEngagement.finished),
          _s(_t('w2', ['Thriller', 'Mystery']), PickEngagement.started, daysAgo: 2),
          _s(_t('w3', ['Comedy']), PickEngagement.saved, daysAgo: 1),
        ],
        rows: [
          [_t('pop', ['Comedy']), _t('w1', ['Thriller']), _t('thr', ['Thriller'])],
          [_t('w3', ['Comedy']), _t('mys', ['Mystery'])],
        ],
      );
      final picks = buildPicks(input);
      expect(picks.personal, isTrue);
      expect(_ids(picks.top), isNot(anyOf(contains('w1'), contains('w2'), contains('w3'))));
      expect(_ids(picks.top).first, 'thr', reason: 'a thriller fits best, even below a popular comedy');
      expect(_ids(picks.top), containsAll(['pop', 'mys']));
    });

    test('a title in two rows is one candidate, with its best place and every genre', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        rows: [
          [_t('x', ['Drama']), _t('y', ['Drama'])],
          [_t('y', ['Crime'])],
        ],
      ));
      expect(_ids(picks.top), ['x', 'y']);
      final cands = pickCandidates([
        [_t('x', ['Drama']), _t('y', ['Drama'])],
        [_t('y', ['Crime'])],
      ]);
      final y = cands.firstWhere((c) => c.title.id == 'y');
      expect(y.place, 0, reason: 'first in the second row');
      expect(y.genres, ['Drama', 'Crime']);
    });

    test('popularity breaks a tie, then a newer year', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        signals: [_s(_t('seen', ['Drama']), PickEngagement.finished)],
        rows: [
          [_t('first', ['Drama'], year: '2020'), _t('second', ['Drama'], year: '2020'), _t('third', ['Drama'], year: '2020')],
        ],
      ));
      expect(_ids(picks.top), ['first', 'second', 'third'], reason: 'the same fit, so the higher place leads');
      final fresh = buildPicks(PickInput(
        nowMs: _now,
        signals: [_s(_t('seen', ['Drama']), PickEngagement.finished)],
        rows: [
          [_t('old', ['Drama'], year: '1990')],
          [_t('new', ['Drama'], year: '2024-2026')],
        ],
      ));
      expect(_ids(fresh.top), ['new', 'old'], reason: 'same place in their rows, so the newer one leads');
    });

    test('no more than three in a row share a main genre', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        signals: [_s(_t('seen', ['Drama']), PickEngagement.finished), _s(_t('seen2', ['Comedy']), PickEngagement.started, daysAgo: 30)],
        rows: [
          [for (var i = 0; i < 6; i++) _t('d$i', ['Drama']), _t('c', ['Comedy'])],
        ],
      ));
      expect(_ids(picks.top).take(5), ['d0', 'd1', 'd2', 'c', 'd3']);
    });

    test('a recent search lifts the titles it names', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        searches: ['harbour'],
        rows: [
          [_t('a', ['Drama']), const MetaPreview(id: 'h', type: 'movie', name: 'Quiet Harbour', genres: ['Drama'])],
        ],
      ));
      expect(_ids(picks.top).first, 'h');
    });

    test('with no history yet, the popular titles lead and nothing is personal', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        rows: [
          [_t('a1', ['Drama']), _t('a2', ['Drama'])],
          [_t('b1', ['Comedy']), _t('b2', ['Comedy'])],
        ],
      ));
      expect(picks.personal, isFalse);
      expect(_ids(picks.top), ['a1', 'b1', 'a2', 'b2'], reason: 'each row\'s first titles come first');
      expect(picks.because, isEmpty);
    });

    test('a large set is worked out on another isolate with the same answer', () async {
      final input = PickInput(
        nowMs: _now,
        signals: [for (var i = 0; i < 40; i++) _s(_t('s$i', [i.isEven ? 'Drama' : 'Crime']), PickEngagement.finished, daysAgo: i)],
        rows: [
          for (var r = 0; r < 20; r++) [for (var i = 0; i < 60; i++) _t('r$r-$i', [(['Drama', 'Crime', 'Comedy', 'Horror'])[(r + i) % 4]], year: '${2000 + i % 27}')],
        ],
      );
      expect(pickWorkIsLarge(input), isTrue);
      final off = await buildPicksSoon(input);
      final here = buildPicks(input);
      expect(_ids(off.top), _ids(here.top));
      expect(off.because.map((b) => b.seed.id), here.because.map((b) => b.seed.id));
    });
  });

  group('because you watched', () {
    test('up to two rows, for the latest titles, with shared genres and the same type first', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        signals: [
          _s(_t('old', ['Horror']), PickEngagement.finished, daysAgo: 9),
          _s(_t('show', ['Drama', 'Thriller'], type: 'series'), PickEngagement.half, daysAgo: 1),
          _s(_t('film', ['Comedy']), PickEngagement.saved),
        ],
        rows: [
          [_t('m1', ['Drama', 'Thriller']), _t('s1', ['Drama'], type: 'series'), _t('c1', ['Comedy']), _t('h1', ['Horror']), _t('show', ['Drama'], type: 'series')],
        ],
      ));
      expect(picks.because, hasLength(2));
      expect(picks.because[0].seed.id, 'film');
      expect(picks.because[0].saved, isTrue);
      expect(_ids(picks.because[0].items), ['c1']);
      expect(picks.because[1].seed.id, 'show');
      expect(picks.because[1].saved, isFalse);
      expect(_ids(picks.because[1].items), ['s1', 'm1'], reason: 'a show first for a show, and never the show itself');
    });

    test('a title whose genres are unknown gives no row', () {
      final picks = buildPicks(PickInput(
        nowMs: _now,
        signals: [_s(_t('bare', const []), PickEngagement.finished)],
        rows: [
          [_t('m1', ['Drama'])],
        ],
      ));
      expect(picks.because, isEmpty);
      expect(picks.personal, isFalse, reason: 'nothing is known of the taste');
    });
  });

  group('genres', () {
    test('chips come from the catalogs\' genre options, years left out, liked genres first, each once', () {
      final links = genreLinks([
        (addonId: 1, type: 'movie', catalogId: 'top', options: ['Drama', 'Comedy', 'Horror']),
        (addonId: 1, type: 'movie', catalogId: 'year', options: ['2026', '2025']),
        (addonId: 2, type: 'series', catalogId: 'top', options: ['Comedy', 'Animation']),
      ], {'horror': 1.0});
      expect([for (final l in links) l.genre], ['Horror', 'Drama', 'Comedy', 'Animation']);
      final comedy = links.firstWhere((l) => l.genre == 'Comedy');
      expect((comedy.addonId, comedy.type, comedy.catalogId), (1, 'movie', 'top'), reason: 'the first catalog that has it');
      expect(links.first.path, '/watch/all/1/movie/top?genre=Horror');
    });
  });

  group('trending', () {
    WatchRow row(String id, String name, List<MetaPreview> items) => WatchRow(addonId: 1, addonName: 'A', catalog: AddonCatalog(type: 'movie', id: id, name: name), items: items);

    test('a trending list wins, else the first row with titles', () {
      final a = row('top', 'Popular', [_t('a', const [])]);
      final b = row('tmdb.trending', 'Trending', [_t('b', const [])]);
      expect(trendingRow([a, b])?.catalog.id, 'tmdb.trending');
      expect(trendingRow([row('empty', 'Empty', const []), a])?.catalog.id, 'top');
      expect(trendingRow(const []), isNull);
    });
  });

  group('reading what is kept', () {
    late Directory dir;
    late Store s;
    final asked = <String>[];

    setUp(() {
      asked.clear();
      FlutterSecureStorage.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('vwpk');
      s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      addonHttp = MockClient((r) async {
        final path = r.url.path;
        asked.add(path);
        http.Response json(Object b) => http.Response(jsonEncode(b), 200, headers: {'content-type': 'application/json'});
        if (path.endsWith('/manifest.json')) return json(fakeManifest);
        if (path.endsWith('/catalog/movie/top.json')) return json(fakeMovies);
        if (path.endsWith('/catalog/series/top.json')) return json(fakeShows);
        if (path.endsWith('/meta/series/tt9100001.json')) return json(fakeShowMeta);
        return http.Response('missing', 404);
      });
    });
    tearDown(() {
      addonHttp = null;
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    test('signals, genres and rows come from the database alone', () async {
      await s.addAddon('https://a.example.test/manifest.json');
      await s.loadHomeRows((_) {});
      await s.loadMeta('series', 'tt9100001');
      const show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound');
      s.markWatched(show, [('tt9100001:1:1', 'S1 · E1')]);
      s.saveWatchProgress(meta: const MetaPreview(id: 'tt9000002', type: 'movie', name: 'Ember Line'), videoId: 'tt9000002', posMs: 4000000, lenMs: 5000000);
      s.saveToLibrary(const MetaPreview(id: 'tt9100002', type: 'series', name: 'Low Tide'));
      asked.clear();

      final kept = await s.watchPickInput(searches: ['orchard']);
      expect(asked, isEmpty, reason: 'nothing is asked of an addon');
      final input = kept.input;
      expect(input.searches, ['orchard']);
      final by = {for (final g in input.signals) g.title.id: g};
      expect(by['tt9100001']!.engagement, PickEngagement.finished);
      expect(by['tt9100001']!.title.genres, ['Drama', 'Thriller'], reason: 'read from the kept details');
      expect(by['tt9000002']!.engagement, PickEngagement.half);
      expect(by['tt9000002']!.title.genres, ['Thriller', 'Mystery'], reason: 'the details were never read, so the row\'s copy tells');
      expect(by['tt9100002']!.engagement, PickEngagement.saved);
      expect(kept.rows.map((r) => r.catalog.type), ['movie', 'series']);
      expect(input.rows.expand((r) => r).map((m) => m.id), containsAll(['tt9000001', 'tt9100001']));
      expect(input.genres.single.options, ['Drama', 'Comedy'], reason: 'the year list offers only years');

      final picks = buildPicks(input);
      expect(_ids(picks.top), isNot(contains('tt9100001')));
      expect(picks.personal, isTrue);
    });

    test('with nothing kept there is nothing to pick from, and still nothing is asked', () async {
      await s.addAddon('https://a.example.test/manifest.json');
      asked.clear();
      final kept = await s.watchPickInput();
      expect(asked, isEmpty);
      expect(kept.rows, isEmpty);
      expect(kept.input.rows, isEmpty);
    });
  });
}

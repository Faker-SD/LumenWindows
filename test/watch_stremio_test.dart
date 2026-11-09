import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/stremio.dart';

import 'watch_fixtures.dart';

void main() {
  test('parses a manifest', () {
    final m = AddonManifest.parse(fakeManifest)!;
    expect(m.id, 'test.vesper.meta');
    expect(m.name, 'Test Meta');
    expect(m.version, '1.2.0');
    expect(m.logo, 'https://logos.example.test/meta.png');
    expect(m.types, ['movie', 'series']);
    expect(m.catalogs.map((c) => '${c.type}/${c.id}'), ['movie/top', 'series/top', 'movie/year']);
    expect(m.configurable, isTrue);
    expect(m.configurationRequired, isFalse);
    expect(m.serves('meta', 'series', 'tt0903747'), isTrue);
    expect(m.serves('meta', 'series', 'kitsu:1'), isFalse, reason: 'the top-level prefixes keep it to tt');
    expect(m.serves('stream', 'movie', 'tt1'), isFalse, reason: 'it gives no streams');
  });

  test('a resource object overrides types and prefixes', () {
    final m = AddonManifest.parse(fakeStreamManifest)!;
    expect(m.serves('stream', 'series', 'tt1:1:2'), isTrue);
    expect(m.serves('stream', 'movie', 'kitsu:5'), isTrue);
    expect(m.serves('meta', 'series', 'kitsu:5'), isTrue);
    expect(m.serves('meta', 'movie', 'kitsu:5'), isFalse, reason: 'its meta is series only');
    expect(m.serves('meta', 'series', 'tt1'), isFalse, reason: 'its meta is kitsu only');
    expect(m.catalogs, isEmpty);
  });

  test('catalog extras say what they need', () {
    final m = AddonManifest.parse(fakeManifest)!;
    final top = m.catalogs.first;
    final year = m.catalogs.last;
    expect(top.searchable, isTrue);
    expect(top.needsExtra, isFalse);
    expect(year.searchable, isFalse);
    expect(year.needsExtra, isTrue);
  });

  test('metas parse and skip broken rows', () {
    final list = parseMetas(fakeMovies);
    expect(list.map((m) => m.name), ['The Glass Orchard', 'Ember Line', 'Paper Saints']);
    final first = list.first;
    expect(first.id, 'tt9000001');
    expect(first.type, 'movie');
    expect(first.poster, 'https://image.example.test/t/p/w500/orchard.jpg');
    expect(first.background, 'https://image.example.test/t/p/original/orchard-bg.jpg');
    expect(first.logo, 'https://image.example.test/t/p/w500/orchard-logo.png');
    expect(first.releaseInfo, '2025');
    expect(first.imdbRating, '7.9');
    expect(first.genres, ['Drama']);
    expect(list.last.genres, isEmpty, reason: 'genres that are not a list are ignored');
  });

  test('a series meta orders its episodes, specials last', () {
    final m = parseMeta(fakeShowMeta)!;
    expect(m.name, 'Northbound');
    expect(m.cast, ['Ada Brennick', 'Tomas Ilves']);
    expect(m.director, ['Ilse Marrow']);
    expect(m.runtime, '52 min');
    expect(m.trailers, ['aBcDeFgHiJk']);
    expect(m.videos.map((v) => v.id), ['tt9100001:1:1', 'tt9100001:1:2', 'tt9100001:2:1', 'tt9100001:0:1']);
    expect(m.videos.last.title, 'Behind the Road', reason: 'an episode may name itself with name');
    expect(m.seasons, [1, 2, 0]);
    expect(m.videos.first.thumbnail, 'https://image.example.test/e1.jpg');
    expect(m.videos[1].overview, 'A storm closes the pass.');
  });

  test('a rich meta gives cast photos and roles, trailers and facts', () {
    final m = parseMeta(fakeRichMovieMeta)!;
    expect(m.castMembers.map((c) => c.name), ['Marla Quist', 'Corin Vale'], reason: 'one with no name is dropped');
    expect(m.cast, ['Marla Quist', 'Corin Vale'], reason: 'the names alone still read');
    expect(m.castMembers.first.character, 'Detective Hale');
    expect(m.castMembers.first.photo, 'https://image.example.test/t/p/w276_and_h350_face/marla.jpg');
    expect(m.castMembers.last.character, isNull, reason: 'an empty role is no role');
    expect(m.castMembers.last.photo, isNull);
    expect(m.director, ['Pell Andrade']);
    expect(m.writers, ['Juno Sarr', 'Teodor Laine']);
    expect(m.certification, 'R', reason: 'the local rating wins');
    expect(m.status, 'Released');
    expect(m.released, '2026-01-16T00:00:00.000Z');
    expect(m.country, 'United States');
    expect(m.language, 'en');
    expect(m.awards, '2 wins & 5 nominations');
    expect(m.runtime, '93 min');
    expect(m.trailerClips.map((c) => '${c.ytId} ${c.name}'), ['tRaIlEr0001 Official trailer', 'tEaSeR00002 Teaser'], reason: 'one trailer named twice shows once');
    expect(m.trailers, ['tRaIlEr0001', 'tEaSeR00002']);
  });

  test('plain fields and links fill in what a meta leaves out', () {
    final m = parseMeta(fakePlainMovieMeta)!;
    expect(m.runtime, '101 min', reason: 'a bare number is minutes');
    expect(m.writers, ['Ines Ho', 'Bram Kettle'], reason: 'a comma list splits');
    expect(m.cast, ['Lio Fenn', 'Ada Moor'], reason: 'from the links');
    expect(m.castMembers.first.character, isNull);
    expect(m.director, ['Ruth Ober']);
    expect(m.genres, ['Drama']);
    expect(m.country, 'Canada, France');
    expect(m.certification, isNull);
    expect(m.trailerClips, isEmpty);
    expect(parseMeta(fakeShowMeta)!.trailerClips.single.name, 'Trailer', reason: 'a trailer named by its kind');
  });

  test('odd shapes in the extras are skipped, never thrown', () {
    final m = parseMeta({
      'meta': {
        'id': 'tt1',
        'type': 'movie',
        'name': 'Odd',
        'app_extras': 'no',
        'cast': [3, null, 'Real Name', {'name': 'In a map'}],
        'links': {'name': 'x'},
        'trailers': ['x', 4],
        'trailerStreams': [{'title': 'No id'}],
        'writers': 7,
        'country': 5,
        'runtime': true,
      },
    })!;
    expect(m.cast, ['Real Name', 'In a map']);
    expect(m.writers, isEmpty);
    expect(m.trailerClips, isEmpty);
    expect(m.country, isNull);
    expect(m.runtime, isNull);
    final odd = parseMeta({
      'meta': {
        'id': 'tt2',
        'type': 'movie',
        'name': 'Odder',
        'app_extras': {'cast': 'no', 'directors': [1], 'certification': 4},
      },
    })!;
    expect(odd.castMembers, isEmpty);
    expect(odd.director, isEmpty);
    expect(odd.certification, isNull);
  });

  test('episodes that tie keep the addon\'s order, and videos with no season go last', () {
    // Over 32, so the sort is not the small one that happens to keep order.
    final m = parseMeta({
      'meta': {
        'id': 'tt1',
        'type': 'series',
        'name': 'Ties',
        'videos': [
          {'id': 'loose', 'title': 'No season'},
          for (var i = 0; i < 60; i++) {'id': 'x:$i', 'title': 'Part $i', 'season': 1},
          {'id': 'first', 'title': 'Numbered', 'season': 1, 'episode': 1},
        ],
      },
    })!;
    expect(m.videos.map((v) => v.id), [for (var i = 0; i < 60; i++) 'x:$i', 'first', 'loose']);
  });

  test('bad json gives null or empty, never throws', () {
    for (final bad in <Object?>[null, 'x', 3, [], {'metas': 'no'}, {'meta': []}, {'manifest': {}}]) {
      expect(AddonManifest.parse(bad), isNull);
      expect(parseMetas(bad), isEmpty);
      expect(parseMeta(bad), isNull);
    }
    expect(AddonManifest.parse({'id': 'x', 'name': 'X'}), isNull, reason: 'no resources means not an addon');
  });

  group('season posters from app_extras', () {
    Map<int, String> posters(List<Object?> given, List<int> seasons) {
      final m = parseMeta({
        'meta': {
          'id': 'show',
          'type': 'series',
          'name': 'Show',
          'app_extras': {'seasonPosters': given},
          'videos': [
            for (final (i, s) in seasons.indexed) {'id': 'show:$s:$i', 'title': 'Episode', 'season': s, 'episode': i},
          ],
        },
      })!;
      return m.seasonPosters;
    }

    test('a leading empty place for specials does not shift the seasons', () {
      expect(posters([null, 'a.jpg', 'b.jpg', 'c.jpg'], [1, 2, 3]), {1: 'a.jpg', 2: 'b.jpg', 3: 'c.jpg'});
      expect(posters([null, 'a.jpg', null, 'c.jpg'], [1, 2, 3]), {1: 'a.jpg', 3: 'c.jpg'});
    });

    test('as many posters as seasons go to them in order, even with gaps in the numbers', () {
      expect(posters([null, 'b.jpg', 'c.jpg'], [1, 2, 3]), {2: 'b.jpg', 3: 'c.jpg'});
      expect(posters(['a.jpg', 'c.jpg'], [3, 1, 3]), {1: 'a.jpg', 3: 'c.jpg'});
    });

    test('otherwise the first poster is season 1', () {
      expect(posters([null, 'b.jpg'], []), {2: 'b.jpg'});
      expect(posters(['a.jpg', 'b.jpg', 'c.jpg'], [1, 2]), {1: 'a.jpg', 2: 'b.jpg', 3: 'c.jpg'});
    });

    test('objects that name their season and picture are read too', () {
      expect(posters([{'season': 2, 'poster': 'b.jpg'}, {'season': 1, 'url': 'a.jpg'}, 'junk', 7], [1, 2]), {1: 'a.jpg', 2: 'b.jpg'});
    });

    test('a title with none has an empty map', () {
      expect(parseMeta(fakeShowMeta)!.seasonPosters, isEmpty);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_release.dart';
import 'package:vesper/core/addons/watch_trailers.dart';

// A film only in cinemas says so, with when it comes to streaming; and a
// title's page shows a few trailers, not every teaser.

Map<String, Object?> _country(String c, List<(int, String)> dates) => {
  'iso_3166_1': c,
  'release_dates': [for (final (t, d) in dates) {'type': t, 'release_date': d, 'certification': ''}],
};

void main() {
  final now = DateTime.utc(2026, 8, 1);

  group('release dates', () {
    test('the person\'s country first, the US for a date it lacks', () {
      final r = readRelease({
        'results': [
          _country('US', [(3, '2026-07-17T00:00:00.000Z'), (4, '2026-10-06T00:00:00.000Z')]),
          _country('CA', [(3, '2026-07-18T00:00:00.000Z')]),
        ],
      }, 'CA');
      expect(r.cinema, DateTime.utc(2026, 7, 18));
      expect(r.streaming, DateTime.utc(2026, 10, 6));
    });

    test('a limited release counts when there is no wide one', () {
      final r = readRelease({
        'results': [_country('US', [(2, '2026-06-01T00:00:00.000Z')])],
      }, 'US');
      expect(r.cinema, DateTime.utc(2026, 6, 1));
      expect(r.streaming, isNull);
    });

    test('an odd reply reads as nothing known', () {
      final r = readRelease({'results': 'no'}, 'US');
      expect(r.cinema, isNull);
      expect(r.streaming, isNull);
      expect(releaseNote(r, now), isNull);
    });
  });

  group('what the page says', () {
    test('in cinemas, with its streaming date', () {
      final n = releaseNote(FilmRelease(cinema: DateTime.utc(2026, 7, 17), streaming: DateTime.utc(2026, 10, 6)), now)!;
      expect(n.tag, 'In cinemas');
      expect(n.line, 'Expected on streaming from October 6, 2026');
    });

    test('in cinemas, with no streaming date yet', () {
      final n = releaseNote(FilmRelease(cinema: DateTime.utc(2026, 7, 17)), now)!;
      expect(n.line, 'Not out for streaming yet');
    });

    test('not in cinemas yet', () {
      final n = releaseNote(FilmRelease(cinema: DateTime.utc(2026, 12, 18)), now)!;
      expect(n.tag, 'Coming to cinemas');
      expect(n.line, 'In cinemas from December 18, 2026');
    });

    test('nothing once it streams, or long after its cinema run', () {
      expect(releaseNote(FilmRelease(cinema: DateTime.utc(2026, 5, 1), streaming: DateTime.utc(2026, 7, 1)), now), isNull);
      expect(releaseNote(FilmRelease(cinema: DateTime.utc(2025, 9, 1)), now), isNull);
    });

    test('only recent or unknown films are asked about', () {
      expect(mayBeInCinemas('2026-07-17T00:00:00.000Z', '2026', now), isTrue);
      expect(mayBeInCinemas('2019-03-01T00:00:00.000Z', '2019', now), isFalse);
      expect(mayBeInCinemas(null, '2020', now), isFalse);
      expect(mayBeInCinemas(null, null, now), isTrue);
    });
  });

  group('trailers', () {
    test('full trailers first, two teasers at most, six in all', () {
      final all = [
        for (var i = 1; i <= 8; i++) MetaTrailer('t$i', name: 'Teaser $i', kind: 'Teaser'),
        for (var i = 1; i <= 6; i++) MetaTrailer('f$i', name: 'Trailer ${'I' * i}', kind: 'Trailer'),
      ];
      final picks = trailerPicks(all);
      expect(picks.length, trailersShown);
      expect(picks.where((t) => t.kind == 'Teaser').length, teasersShown);
      expect(picks.where((t) => t.kind == 'Trailer').map((t) => t.ytId), ['f1', 'f2', 'f3', 'f4']);
    });

    test('unnamed trailers all count', () {
      expect(trailerPicks(const [MetaTrailer('a'), MetaTrailer('b')]).length, 2);
    });
  });
}

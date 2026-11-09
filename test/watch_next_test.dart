import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_next.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/screens/watch/watch_next.dart';

// The player's sums, kept apart from the screen so they test without video.

List<WatchStream> _streams(List<Map<String, Object?>> raw, {int addon = 1}) => parseStreams({'streams': raw}, addonId: addon, addonName: 'Test Streams');

const _eps = [
  MetaVideo(id: 's:1:1', title: 'One', season: 1, episode: 1),
  MetaVideo(id: 's:1:2', title: 'Two', season: 1, episode: 2),
  MetaVideo(id: 's:2:1', title: 'Three', season: 2, episode: 1),
  MetaVideo(id: 's:0:1', title: 'Special', season: 0, episode: 1),
  MetaVideo(id: 's:0:2', title: 'Special two', season: 0, episode: 2),
];

void main() {
  group('up next timing', () {
    const len = Duration(minutes: 50);
    Duration at(double f) => Duration(milliseconds: (len.inMilliseconds * f).round());

    test('waits, then looks streams up at 80%, then shows the card 30 s before the end', () {
      expect(upNextAt(at(0.5), len), UpNext.wait);
      expect(upNextAt(at(0.799), len), UpNext.wait);
      expect(upNextAt(at(0.80), len), UpNext.fetch);
      expect(upNextAt(at(0.95), len), UpNext.fetch, reason: 'not minutes early on a long episode');
      expect(upNextAt(len - const Duration(seconds: 31), len), UpNext.fetch);
      expect(upNextAt(len - upNextLeft, len), UpNext.show);
      expect(upNextAt(len, len), UpNext.show);
      const short = Duration(minutes: 22);
      expect(upNextAt(short - const Duration(seconds: 100), short), UpNext.fetch, reason: 'not over the last scene of a short one');
    });

    test('the end credits from the skip-times list show the card when they start', () {
      final credits = len - const Duration(minutes: 2);
      expect(upNextAt(credits - const Duration(seconds: 1), len, creditsAt: credits), UpNext.fetch);
      expect(upNextAt(credits, len, creditsAt: credits), UpNext.show);
      expect(upNextAt(const Duration(minutes: 3), len, creditsAt: const Duration(minutes: 2)), UpNext.wait, reason: 'opening credits are not the end');
    });

    test('a credits chapter in the second half shows the card early', () {
      expect(upNextAt(at(0.7), len, chapter: 'End Credits'), UpNext.show);
      expect(upNextAt(at(0.7), len, chapter: 'Outro'), UpNext.show);
      expect(upNextAt(at(0.7), len, chapter: 'Chapter 7'), UpNext.wait);
      expect(upNextAt(at(0.1), len, chapter: 'Opening credits'), UpNext.wait, reason: 'opening credits are not the end');
    });

    test('nothing happens before the length is known', () {
      expect(upNextAt(const Duration(minutes: 3), Duration.zero), UpNext.wait);
    });

    test('the card line says where the next stream comes from', () {
      expect(upNextLine(same: true, left: const Duration(seconds: 10)), 'Same source, starts in 10s');
      expect(upNextLine(same: false, left: const Duration(minutes: 3, seconds: 20)), 'Best stream, starts in 4 min');
      expect(upNextLine(same: null, left: const Duration(seconds: 30), loading: true), 'Finding a stream');
      expect(upNextLine(same: null, left: const Duration(seconds: 30)), 'Pick a stream when it ends');
    });
  });

  group('the previous episode', () {
    test('goes back in order, across seasons', () {
      expect(previousVideo(_eps, 's:1:2')?.id, 's:1:1');
      expect(previousVideo(_eps, 's:2:1')?.id, 's:1:2');
    });

    test('the first episode has none', () {
      expect(previousVideo(_eps, 's:1:1'), isNull);
      expect(previousVideo(_eps, 'nope'), isNull);
    });

    test('a special goes back only to another special', () {
      expect(previousVideo(_eps, 's:0:2')?.id, 's:0:1');
      expect(previousVideo(_eps, 's:0:1'), isNull);
    });
  });

  group('the next episode', () {
    test('follows in order, across seasons', () {
      expect(nextVideo(_eps, 's:1:1')?.id, 's:1:2');
      expect(nextVideo(_eps, 's:1:2')?.id, 's:2:1');
    });

    test('the last real episode is not followed by a special', () {
      expect(nextVideo(_eps, 's:2:1'), isNull);
    });

    test('specials follow each other', () {
      expect(nextVideo(_eps, 's:0:1')?.id, 's:0:2');
      expect(nextVideo(_eps, 's:0:2'), isNull);
    });

    test('an unknown id has no next', () {
      expect(nextVideo(_eps, 'nope'), isNull);
    });

    test('a video with no season is never Up next, and has no next of its own', () {
      const eps = [MetaVideo(id: 's:1:1', title: 'One', season: 1, episode: 1), MetaVideo(id: 'extra', title: 'Extra'), MetaVideo(id: 'extra2', title: 'Extra two')];
      expect(nextVideo(eps, 's:1:1'), isNull);
      expect(nextVideo(eps, 'extra'), isNull);
    });

    test('a title page\'s Play skips a video with no season after the last episode', () {
      const show = Meta(
        id: 's',
        type: 'series',
        name: 'Show',
        videos: [
          MetaVideo(id: 's:1:1', title: 'One', season: 1, episode: 1),
          MetaVideo(id: 'extra', title: 'Extra'),
        ],
      );
      const done = WatchProgress(type: 'series', id: 's', videoId: 's:1:1', posMs: 100, lenMs: 100, name: 'Show', at: 0);
      expect(nextToWatch(show, done).videoId, isNot('extra'));
    });
  });

  group('picking the next stream', () {
    test('the same binge group wins', () {
      final now = _streams([
        {
          'name': '[TB⚡] Duck\n1080p',
          'description': 'S01E03.1080p\n⚙️ FLUX',
          'url': 'https://cdn.example.test/a',
          'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX'},
        },
      ]).single;
      final next = _streams([
        {
          'name': '[TB⚡] Duck\n4K',
          'description': 'S01E04.2160p\n⚙️ OTHER',
          'url': 'https://cdn.example.test/b',
          'behaviorHints': {'bingeGroup': 'duck|2160p|OTHER'},
        },
        {
          'name': '[TB⚡] Duck\n1080p',
          'description': 'S01E04.1080p\n⚙️ FLUX',
          'url': 'https://cdn.example.test/c',
          'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX'},
        },
      ]);
      final (s, sameSource) = pickNext(now, rankStreams(next))!;
      expect(s, same(next[1]));
      expect(sameSource, isTrue);
    });

    test('with no binge group, the same release group at the same quality', () {
      final now = _streams([
        {'name': '[RD+] Duck\n1080p', 'description': 'Show.S01E03.1080p\n⚙️ NTb', 'url': 'https://cdn.example.test/a'},
      ]).single;
      final next = _streams([
        {'name': '[RD+] Duck\n4K', 'description': 'Show.S01E04.2160p\n⚙️ NTb', 'url': 'https://cdn.example.test/b'},
        {'name': '[RD+] Duck\n1080p', 'description': 'Show.S01E04.1080p\n⚙️ NTb', 'url': 'https://cdn.example.test/c'},
      ]);
      final (s, sameSource) = pickNext(now, rankStreams(next))!;
      expect(s, same(next[1]));
      expect(sameSource, isTrue);
    });

    test('else the best ready stream', () {
      final now = _streams([
        {'name': '[RD+] Duck\n1080p', 'description': 'x\n⚙️ NTb', 'url': 'https://cdn.example.test/a'},
      ]).single;
      final next = _streams([
        {'name': 'Duck download\n4K', 'description': 'y', 'url': 'https://cdn.example.test/b'},
        {'name': '[RD+] Duck\n720p', 'description': 'z\n⚙️ OTHER', 'url': 'https://cdn.example.test/c'},
      ]);
      final (s, sameSource) = pickNext(now, rankStreams(next))!;
      expect(s, same(next[1]), reason: 'the ready one, though smaller');
      expect(sameSource, isFalse);
    });

    test('nothing ready means no pick', () {
      final now = _streams([
        {'name': '[RD+] Duck', 'url': 'https://cdn.example.test/a'},
      ]).single;
      expect(
        pickNext(
          now,
          _streams([
            {'name': 'Duck download', 'url': 'https://cdn.example.test/b'},
          ]),
        ),
        isNull,
      );
      expect(pickNext(now, const []), isNull);
    });
  });

  group('after a failure', () {
    test('the best ranked stream not tried yet, never a torrent', () {
      final all = _streams([
        {'name': '[TB⚡] A\n4K', 'url': 'https://cdn.example.test/1'},
        {'name': 'B', 'infoHash': 'abc'},
        {'name': '[TB⚡] C\n1080p', 'url': 'https://cdn.example.test/2'},
      ]);
      expect(nextRanked(all, [all[0]]), same(all[2]));
      expect(nextRanked(all, [all[0], all[2]]), isNull);
    });

    test('a copy of a tried stream counts as tried', () {
      final a = _streams([
        {'name': '[TB⚡] A', 'url': 'https://cdn.example.test/1'},
      ]);
      final b = _streams([
        {'name': '[TB⚡] A', 'url': 'https://cdn.example.test/1'},
      ]);
      expect(nextRanked(a, b), isNull);
    });
  });

  group('chapters', () {
    test('read from the engine, in order, with a fallback name', () {
      final cs = parseChapters('[{"title":"Intro","time":0},{"time":90.5},{"title":"End Credits","time":2900}]');
      expect([for (final c in cs) c.title], ['Intro', 'Chapter 2', 'End Credits']);
      expect(cs[1].start, const Duration(milliseconds: 90500));
    });

    test('anything unreadable is no chapters', () {
      expect(parseChapters(null), isEmpty);
      expect(parseChapters(''), isEmpty);
      expect(parseChapters('not json'), isEmpty);
      expect(parseChapters('{"a":1}'), isEmpty);
    });

    test('the chapter playing', () {
      final cs = parseChapters('[{"title":"Intro","time":0},{"title":"Middle","time":100}]');
      expect(chapterAt(cs, const Duration(seconds: 50))?.title, 'Intro');
      expect(chapterAt(cs, const Duration(seconds: 100))?.title, 'Middle');
      expect(chapterAt(const [], const Duration(seconds: 1)), isNull);
    });
  });

  test('a held seek key goes 10, 20, 30 then 60 seconds', () {
    expect(holdSeek(0).inSeconds, 10);
    expect(holdSeek(8).inSeconds, 20);
    expect(holdSeek(16).inSeconds, 30);
    expect(holdSeek(40).inSeconds, 60);
  });

  test('the stream line reads quality, HDR and the addon', () {
    final s = _streams([
      {'name': '[TB⚡] Duck\n4K', 'description': 'x.2160p.HDR10', 'url': 'https://cdn.example.test/1'},
      {'name': '[TB⚡] Duck', 'description': 'x.720p', 'url': 'https://cdn.example.test/2'},
      {'name': 'Duck', 'url': 'https://cdn.example.test/3'},
    ]);
    expect(streamLine(s[0]), '4K HDR · Test Streams');
    expect(streamLine(s[1]), '720p · Test Streams');
    expect(streamLine(s[2]), 'Test Streams');
    expect(streamLine(s[0]).contains('cdn.example.test'), isFalse);
  });

  group('seen to the end', () {
    const len = Duration(minutes: 21);
    test('in the end credits counts as watched, so the episode is marked', () {
      expect(keptAt(const Duration(minutes: 19), len, chapter: 'End Credits'), len.inMilliseconds);
    });
    test('near the end with no chapters counts as watched', () {
      expect(keptAt(const Duration(seconds: 1170), len), len.inMilliseconds);
    });
    test('partway, or opening credits, keeps the real place', () {
      expect(keptAt(const Duration(minutes: 10), len), const Duration(minutes: 10).inMilliseconds);
      expect(keptAt(const Duration(minutes: 1), len, chapter: 'Opening Credits'), const Duration(minutes: 1).inMilliseconds);
    });
  });

  group('is it out', () {
    final now = DateTime.utc(2026, 11, 6, 12);
    MetaVideo ep(int s, int e, [String? on]) => MetaVideo(id: 'a:$s:$e', title: 'E$e', season: s, episode: e, released: on);
    final show = [
      ep(1, 1, '2026-10-01T00:00:00.000Z'),
      ep(1, 2),
      ep(1, 3, '2026-10-15T00:00:00.000Z'),
      ep(1, 4, '2026-11-06T00:00:00.000Z'),
      ep(1, 5, '2026-11-13T00:00:00.000Z'),
      ep(2, 1),
    ];

    test('a plain air day counts from the evening, not midnight in London', () {
      expect(isOut(show, show[3], now), isFalse, reason: 'noon on its day');
      expect(isOut(show, show[3], DateTime.utc(2026, 11, 6, 21)), isTrue);
    });

    test('no date: out when a later one is, never a placeholder after the last', () {
      expect(isOut(show, show[1], now), isTrue);
      expect(isOut(show, show[5], now), isFalse);
      expect(outVideos(show, now), {'a:1:1', 'a:1:2', 'a:1:3'});
    });

    test('a list with no dates at all is all out', () {
      expect(outVideos([ep(1, 1), ep(1, 2)], now), {'a:1:1', 'a:1:2'});
      expect(isOut([ep(1, 1), ep(1, 2)], ep(1, 2), now), isTrue);
    });

    test('Up next never offers an episode not out yet', () {
      expect(nextVideo(show, 'a:1:2', at: now)?.id, 'a:1:3');
      expect(nextVideo(show, 'a:1:3', at: now), isNull);
      expect(nextVideo(show, 'a:1:3', at: DateTime.utc(2026, 11, 7))?.id, 'a:1:4');
    });

    test('Continue watching still keeps a dated episode to come, but not a placeholder', () {
      expect(nextUnwatched(show, 'a:1:4', const {}, at: DateTime.utc(9999))?.id, 'a:1:5');
      expect(nextUnwatched(show, 'a:1:5', const {}, at: DateTime.utc(9999)), isNull);
    });
  });
}

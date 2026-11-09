import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/skip_learn.dart';
import 'package:vesper/core/addons/skip_times.dart';
import 'package:vesper/core/addons/watch_next.dart' show WatchChapter;
import 'package:vesper/core/addons/watch_playing.dart';
import 'package:vesper/core/data/skip_data.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

// Skip intro, recap and credits beyond the file's own chapters: reading the
// skip-times list's reply, learning an intro from the person's jumps, and which
// one wins. All with fakes; nothing here reaches the network.

const _s = Duration(seconds: 1);
Duration _sec(num n) => Duration(milliseconds: (n * 1000).round());

// Shaped like the example reply in IntroDB's docs (https://introdb.app/docs).
const _docsSample = {
  'imdb_id': 'tt0903747',
  'media_type': 'tv',
  'is_movie': false,
  'season': 1,
  'episode': 1,
  'intro': {'start_sec': 2.5, 'end_sec': 58.0, 'start_ms': 2500, 'end_ms': 58000, 'confidence': 0.92, 'submission_count': 14, 'updated_at': '2026-01-10T12:00:00Z'},
  'recap': null,
  'outro': null,
  'post_credits': null,
  'no_intro': false,
  'no_recap': true,
  'no_outro': false,
};

const _full = {
  'imdb_id': 'tt9100001',
  'season': 2,
  'episode': 3,
  'recap': {'start_sec': 0, 'end_sec': 45},
  'intro': {'start_sec': 50, 'end_sec': 95},
  'outro': {'start_sec': 2400, 'end_sec': 2460},
  'post_credits': {'start_sec': 2460, 'end_sec': 2500},
};

void main() {
  group('reading the reply', () {
    test("the docs' example gives one intro", () {
      final t = parseSkipTimes(_docsSample)!;
      expect(t.spots, [SkipSpot(SkipKind.intro, _sec(2.5), _sec(58))]);
      expect(t.introKnown, isTrue);
      expect(t.postCredits, isFalse);
      expect(t.creditsAt, isNull);
    });

    test('Up next starts at the credits, unless a scene follows them', () {
      expect(parseSkipTimes(_full)!.postCredits, isTrue);
      expect(parseSkipTimes(_full)!.creditsAt, isNull, reason: 'the card waits for the scene after the credits');
      final plain = parseSkipTimes({..._full, 'post_credits': null})!;
      expect(plain.creditsAt, _sec(2400));
    });

    test('recap, intro and credits; the scene after the credits is never skipped', () {
      final t = parseSkipTimes(_full)!;
      expect(t.spots, [SkipSpot(SkipKind.recap, Duration.zero, _sec(45)), SkipSpot(SkipKind.intro, _sec(50), _sec(95)), SkipSpot(SkipKind.credits, _sec(2400), _sec(2460))]);
      expect(t.spots.map((s) => s.label), ['Skip recap', 'Skip intro', 'Skip credits']);
    });

    test('milliseconds when seconds are missing; broken or tiny parts are dropped', () {
      final t = parseSkipTimes({
        'intro': {'start_ms': 1000, 'end_ms': 31000},
        'recap': {'start_sec': 'soon', 'end_sec': 20},
        'outro': {'start_sec': 100, 'end_sec': 101},
      })!;
      expect(t.spots, [SkipSpot(SkipKind.intro, _s, _sec(31))]);
    });

    test('"no intro" counts as knowing the intro; anything not a map is no reply', () {
      expect(parseSkipTimes({'intro': null, 'no_intro': true})!.introKnown, isTrue);
      expect(parseSkipTimes({'intro': null})!.introKnown, isFalse);
      expect(parseSkipTimes([1, 2]), isNull);
      expect(parseSkipTimes('nope'), isNull);
    });
  });

  group('asking the list', () {
    final asked = <Uri>[];
    var reply = http.Response(jsonEncode(_docsSample), 200);
    setUp(() {
      asked.clear();
      clearSkipTimes();
      skipTimesOn = true;
      skipTimesHttp = MockClient((r) async {
        asked.add(r.url);
        return reply;
      });
    });
    tearDown(() {
      skipTimesOn = false;
      skipTimesHttp = null;
      reply = http.Response(jsonEncode(_docsSample), 200);
    });

    test('sends only the IMDb id, season and episode, once per episode', () async {
      final t = await skipTimesFor('tt0903747:1:1');
      expect(t!.spots.single.kind, SkipKind.intro);
      expect(asked.single.toString(), 'https://api.introdb.app/segments?imdb_id=tt0903747&season=1&episode=1');
      await skipTimesFor('tt0903747:1:1');
      expect(asked, hasLength(1), reason: 'kept for the run');
    });

    test('a film is asked by its id alone', () async {
      await skipTimesFor('tt0111161', movie: true);
      expect(asked.single.queryParameters, {'imdb_id': 'tt0111161', 'is_movie': 'true'});
    });

    test('ids that are not IMDb ids are never sent', () async {
      expect(await skipTimesFor('tmdb:1399:1:1'), isNull);
      expect(await skipTimesFor('tt0903747'), isNull, reason: 'an episode needs its season and number');
      expect(asked, isEmpty);
    });

    test('nothing known is an answer; a refusal is not kept, so it is asked again', () async {
      reply = http.Response('{"error":"not found"}', 404);
      expect((await skipTimesFor('tt1:1:1'))!.spots, isEmpty);
      await skipTimesFor('tt1:1:1');
      expect(asked, hasLength(1));
      reply = http.Response('{"limit":60}', 429);
      expect(await skipTimesFor('tt2:1:1'), isNull);
      await skipTimesFor('tt2:1:1');
      expect(asked, hasLength(3));
    });

    test('off, nothing is asked', () async {
      skipTimesOn = false;
      expect(await skipTimesFor('tt0903747:1:1'), isNull);
      expect(asked, isEmpty);
    });
  });

  group('learning from the person\'s jumps', () {
    final t0 = DateTime(2026, 11, 5, 20);
    DateTime at(int s) => t0.add(Duration(seconds: s));

    test('one timeline click of 30 s to 3 min in the first 6 minutes is an intro, once it goes quiet', () {
      final l = IntroLearner();
      expect(l.seeked(_sec(40), _sec(130), at(0)), isNull);
      expect(l.settle(at(2)), isNull, reason: 'more jumps may follow');
      expect(l.settle(at(5)), SkipSpot(SkipKind.intro, _sec(40), _sec(130)));
      expect(l.settle(at(9)), isNull, reason: 'learned once');
    });

    test('forward presses a moment apart join into one run', () {
      final l = IntroLearner();
      var pos = _sec(20);
      for (var i = 0; i < 6; i++) {
        expect(l.seeked(pos, pos + _sec(10), at(i)), isNull);
        pos += _sec(11);
      }
      expect(l.settle(at(10)), SkipSpot(SkipKind.intro, _sec(20), _sec(85)));
    });

    test('a new jump after a pause ends the run before it', () {
      final l = IntroLearner();
      l.seeked(_sec(10), _sec(70), at(0));
      expect(l.seeked(_sec(600), _sec(610), at(30)), SkipSpot(SkipKind.intro, _sec(10), _sec(70)));
    });

    test('too short, too long, too late, or backwards is not an intro', () {
      for (final (from, to) in [(_sec(10), _sec(30)), (_sec(10), _sec(200)), (const Duration(minutes: 7), const Duration(minutes: 8)), (_sec(120), _sec(60))]) {
        final l = IntroLearner()..seeked(from, to, at(0));
        expect(l.finish(), isNull, reason: '$from to $to');
      }
    });

    test('a jump back inside the run moves its end back', () {
      final l = IntroLearner();
      l.seeked(_sec(30), _sec(150), at(0));
      l.seeked(_sec(151), _sec(110), at(2));
      expect(l.finish(), SkipSpot(SkipKind.intro, _sec(30), _sec(110)));
    });

    test('kept per show in the profile, and read back', () {
      final dir = Directory.systemTemp.createTempSync('vskip');
      final Store s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      addTearDown(() {
        s.dispose();
        dir.deleteSync(recursive: true);
      });
      expect(s.learnedIntro('tt9100001'), isNull);
      s.keepLearnedIntro('tt9100001', SkipSpot(SkipKind.intro, _sec(40), _sec(130)));
      expect(s.learnedIntro('tt9100001'), SkipSpot(SkipKind.intro, _sec(40), _sec(130)));
      expect(s.learnedIntro('tt0000002'), isNull);
    });
  });

  group('order of trust', () {
    const len = Duration(minutes: 45);
    final online = parseSkipTimes(_full)!;
    final learned = SkipSpot(SkipKind.intro, _sec(60), _sec(120));

    test("the file's chapter wins over the list", () {
      const chapters = [WatchChapter('Intro', Duration.zero), WatchChapter('Part one', Duration(seconds: 80))];
      expect(skipFrom(chapters, _sec(60), len, online: online, learned: learned), SkipSpot(SkipKind.intro, Duration.zero, _sec(80)));
      expect(skipFrom(chapters, _sec(85), len, online: online), isNull, reason: "the list's intro is dropped when the file names one");
      expect(skipFrom(chapters, _sec(2410), len, online: online)!.kind, SkipKind.credits, reason: 'the file does not name credits');
    });

    test('with no chapters, the list; with no list, the learned intro two seconds early', () {
      expect(skipFrom(const [], _sec(10), len, online: online, learned: learned), SkipSpot(SkipKind.recap, Duration.zero, _sec(45)));
      expect(skipFrom(const [], _sec(70), len, online: online, learned: learned), SkipSpot(SkipKind.intro, _sec(50), _sec(95)));
      expect(skipFrom(const [], _sec(59), len, learned: learned), SkipSpot(SkipKind.intro, _sec(58), _sec(120)));
      expect(skipFrom(const [], _sec(57), len, learned: learned), isNull);
      expect(skipFrom(const [], _sec(119), len, learned: learned), isNull, reason: 'under two seconds left');
    });

    test('the learned intro waits when the list knows the intro, even that there is none', () {
      expect(skipFrom(const [], _sec(70), len, online: SkipTimes.none, learned: learned)!.to, _sec(120));
      expect(skipFrom(const [], _sec(70), len, online: parseSkipTimes({'no_intro': true}), learned: learned), isNull);
    });

    test('credits that run to the end are left to Up next; credits with more after are offered', () {
      final atEnd = parseSkipTimes({
        'outro': {'start_sec': 2650, 'end_sec': 2690},
      });
      expect(skipFrom(const [], _sec(2660), len, online: atEnd), isNull);
      expect(skipFrom(const [], _sec(2410), len, online: online), SkipSpot(SkipKind.credits, _sec(2400), _sec(2460)));
      expect(skipFrom(const [], _sec(2410), const Duration(minutes: 41), online: online), isNull, reason: 'a shorter cut: the credits reach its end');
    });
  });
}

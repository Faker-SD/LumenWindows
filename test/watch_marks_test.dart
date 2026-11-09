import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_next.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// Watched marks by hand, the history, and Continue watching moving on to the
// next episode once one is finished.

const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', poster: 'https://image.example.test/p.jpg');
const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard');
const _min = 60 * 1000;

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  var asked = 0;

  setUp(() async {
    asked = 0;
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (path.endsWith('/meta/series/tt9100001.json')) {
        asked++;
        return _json(fakeShowMeta);
      }
      return _json({'meta': null});
    });
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwm');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    await s.addAddon('https://a.example.test/k/manifest.json');
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  void finished(String video, {String? label}) => s.saveWatchProgress(meta: _show, videoId: video, posMs: 51 * _min, lenMs: 52 * _min, label: label);
  void started(String video, {String? label}) => s.saveWatchProgress(meta: _show, videoId: video, posMs: 10 * _min, lenMs: 52 * _min, label: label);
  void backdate(String video, DateTime when) => s.db.execute('UPDATE me.watch_progress SET at = ? WHERE video_id = ?', [when.millisecondsSinceEpoch, video]);

  group('marks by hand', () {
    test('a film or episodes marked watched count as finished, and unmarking forgets them', () {
      s.markWatched(_film, [('tt9000001', null)]);
      expect(s.watchedVideos('movie', 'tt9000001'), {'tt9000001'});
      expect(s.watchProgress('movie', 'tt9000001')!.done, isTrue);
      s.markWatched(_show, [('tt9100001:1:1', 'S1 · E1'), ('tt9100001:1:2', 'S1 · E2')]);
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1', 'tt9100001:1:2'});
      expect(s.watchProgress('series', 'tt9100001')!.videoId, 'tt9100001:1:2', reason: 'the last one marked is the newest');
      s.markUnwatched('series', 'tt9100001', ['tt9100001:1:2']);
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
    });

    test('a part watched episode is not counted as watched', () {
      started('tt9100001:1:1');
      expect(s.watchedVideos('series', 'tt9100001'), isEmpty);
    });

    test('marks stamped before a newer place leave that place the newest', () {
      started('tt9100001:1:2');
      final at = s.watchProgress('series', 'tt9100001')!.at;
      s.markWatched(_show, [('tt9100001:1:1', 'S1 · E1')], before: at);
      expect(s.watchProgress('series', 'tt9100001')!.videoId, 'tt9100001:1:2');
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
    });

    test('kids keep none, and each profile has its own', () {
      s.markWatched(_film, [('tt9000001', null)]);
      s.switchProfile(s.createProfile('Sam')!);
      expect(s.watchedVideos('movie', 'tt9000001'), isEmpty);
      s.setPin('1234');
      s.switchProfile(s.createProfile('Bea', kids: true)!);
      s.markWatched(_film, [('tt9000001', null)]);
      expect(s.watchedVideos('movie', 'tt9000001'), isEmpty);
      expect(s.watchHistory(), isEmpty);
    });
  });

  test('the history lists each finished title once, newest first', () async {
    s.markWatched(_film, [('tt9000001', null)]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    finished('tt9100001:1:1', label: 'S1 · E1');
    started('tt9100001:1:2', label: 'S1 · E2');
    final h = s.watchHistory();
    expect(h.map((w) => w.id), ['tt9100001', 'tt9000001']);
    expect(h.first.videoId, 'tt9100001:1:1', reason: 'the newest finished episode, not the one part watched');
  });

  group('Continue watching moves on', () {
    test('a finished episode becomes the next one, at the start, once the details are read', () async {
      finished('tt9100001:1:1', label: 'S1 · E1');
      await s.settleUpNext();
      final w = s.continueWatching().single;
      expect(w.videoId, 'tt9100001:1:2');
      expect(w.upNext, isTrue);
      expect(w.label, 'S1 · E2');
      expect(w.fraction, 0);
      expect(w.name, 'Northbound');
      expect(w.poster, 'https://image.example.test/p.jpg');
      expect(w.newEpisode, isFalse, reason: 'it was out before the one before it was watched');
    });

    test('it asks for the details once, not on every look', () async {
      finished('tt9100001:1:1');
      s.continueWatching();
      s.continueWatching();
      await s.settleUpNext();
      s.continueWatching();
      await s.settleUpNext();
      expect(asked, 1);
    });

    test('an episode that came out after the last one was watched is marked new', () async {
      finished('tt9100001:1:1', label: 'S1 · E1');
      backdate('tt9100001:1:1', DateTime.utc(2026, 3, 5));
      await s.settleUpNext();
      expect(s.continueWatching().single.newEpisode, isTrue);
    });

    test('an episode not out yet waits off the row', () async {
      // Season 2 comes out in 2027 in the made-up details.
      finished('tt9100001:1:2', label: 'S1 · E2');
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty);
    });

    test('a show whose last episode is finished leaves the row', () async {
      finished('tt9100001:2:1', label: 'S2 · E1');
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty);
    });

    test('episodes already marked watched are skipped', () async {
      s.markWatched(_show, [('tt9100001:1:2', 'S1 · E2')]);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      finished('tt9100001:1:1', label: 'S1 · E1');
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty, reason: 'S1E2 is watched and S2E1 is not out yet');
    });

    test('a film that is finished stays off', () async {
      s.markWatched(_film, [('tt9000001', null)]);
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty);
    });

    test('removing a show keeps its watched marks, and it stays off until another episode is finished', () async {
      finished('tt9100001:1:1', label: 'S1 · E1');
      await s.settleUpNext();
      expect(s.continueWatching(), hasLength(1));
      s.forgetWatchProgress('series', 'tt9100001');
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty);
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
    });

    test('removing a show part way through forgets that place and keeps the finished ones', () async {
      finished('tt9100001:1:1');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      started('tt9100001:1:2');
      s.forgetWatchProgress('series', 'tt9100001');
      await s.settleUpNext();
      expect(s.continueWatching(), isEmpty);
      expect(s.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:2'), isNull);
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
    });
  });

  group('the next unwatched episode', () {
    const eps = [
      MetaVideo(id: 's:1:1', title: 'One', season: 1, episode: 1),
      MetaVideo(id: 's:1:2', title: 'Two', season: 1, episode: 2),
      MetaVideo(id: 's:1:3', title: 'Three', season: 1, episode: 3),
      MetaVideo(id: 's:0:1', title: 'Special', season: 0, episode: 1),
    ];
    test('skips watched ones and never runs into the specials', () {
      expect(nextUnwatched(eps, 's:1:1', const {})?.id, 's:1:2');
      expect(nextUnwatched(eps, 's:1:1', const {'s:1:2'})?.id, 's:1:3');
      expect(nextUnwatched(eps, 's:1:1', const {'s:1:2', 's:1:3'}), isNull);
    });
    test('the episode code', () {
      expect(episodeCode(eps[1]), 'S1 · E2');
      expect(episodeCode(const MetaVideo(id: 'x', title: 'x')), isNull);
    });

    const show = Meta(id: 's', type: 'series', name: 'Show', videos: eps);
    WatchProgress at(String video, {bool done = true}) => WatchProgress(type: 'series', id: 's', videoId: video, posMs: done ? 100 : 10, lenMs: 100, name: 'Show', at: 0);

    test('Play goes to the first unwatched episode after the newest finished one', () {
      expect(nextToWatch(show, at('s:1:1'), watched: const {'s:1:1', 's:1:2'}), (videoId: 's:1:3', label: 'Play S1E3'));
      expect(nextToWatch(show, at('s:1:2', done: false), watched: const {'s:1:1'}).label, 'Resume S1E2');
    });

    test('with everything after watched, Play goes to the first episode left, or the start', () {
      expect(nextToWatch(show, at('s:1:3'), watched: const {'s:1:3', 's:1:2'}), (videoId: 's:1:1', label: 'Play S1E1'));
      expect(nextToWatch(show, at('s:1:3'), watched: const {'s:1:1', 's:1:2', 's:1:3'}), (videoId: 's:1:1', label: 'Play'));
    });

    test('Mark watched up to here covers the real episodes before it, in order', () {
      expect(episodesUpTo(eps, eps[1]).map((v) => v.id), ['s:1:1', 's:1:2']);
      expect(episodesUpTo(eps, eps[3]).map((v) => v.id), ['s:1:1', 's:1:2', 's:1:3', 's:0:1'], reason: 'a special marks itself too');
    });
  });

  group('marking from a page', () {
    final meta = parseMeta(fakeShowMeta)!;
    MetaVideo ep(String id) => meta.videos.firstWhere((v) => v.id == id);

    test('marking a later episode makes it the newest, so Continue watching moves past it', () {
      started('tt9100001:1:1');
      markEpisodesWatched(s, meta, [ep('tt9100001:1:1'), ep('tt9100001:1:2')]);
      expect(s.watchProgress('series', 'tt9100001')!.videoId, 'tt9100001:1:2');
      expect(s.watchProgress('series', 'tt9100001')!.label, 'S1 · E2');
    });

    test('marking an earlier episode leaves the place being watched the newest', () {
      started('tt9100001:1:2');
      markEpisodesWatched(s, meta, [ep('tt9100001:1:1')]);
      expect(s.watchProgress('series', 'tt9100001')!.videoId, 'tt9100001:1:2');
      expect(s.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
    });
  });
}

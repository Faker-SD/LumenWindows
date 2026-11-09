import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/capture_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/watch_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/engine.dart';
import 'package:vesper/core/store.dart';

class FakeRecorder implements CaptureRecorder {
  FakeRecorder({this.starts = true, this.data = true});
  final bool starts;
  final bool data;
  bool stopped = false;
  String? path;
  @override
  bool dead = false;
  @override
  Future<bool> start(String path) async {
    this.path = path;
    return starts;
  }

  @override
  Future<void> stop() async => stopped = true;
  @override
  Future<bool> hasData(String path) async => data;
}

void main() {
  // Answers every HTTP request locally, so Store never reaches the score feed.
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  void channel(String id, int number, {String feed = 'one', String? quality, int hidden = 0}) {
    s.db.execute(
      "INSERT INTO item (id, source_id, kind, number, name, title, feed, quality, hidden, url, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, ?, 0)",
      [id, number, 'Name $id', 'Title $id', feed, quality, hidden, 'http://example.test/$id.ts'],
    );
  }

  // One Store for the file: it starts a score refresh that would outlive a
  // store made per test. Tests get clean tables instead.
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('vc');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });

  setUp(() {
    for (final t in ['capture', 'episode', 'resume', 'watched', 'star', 'pref', 'item', 'source']) {
      s.db.execute('DELETE FROM $t');
    }
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
    channel('s1:la', 1);
  });

  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  Row0 row(int id) => s.sql('SELECT * FROM capture WHERE id = ?', [id]).single;
  String state(int id) => row(id)['state'] as String;

  group('scheduling', () {
    test('stores the programme times and padding apart', () {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 60);
      expect(row(id), containsPair('state', 'scheduled'));
      expect(row(id), containsPair('start_at', 1000));
      expect(row(id), containsPair('end_at', 2000));
      expect(row(id), containsPair('pad_s', 60));
      expect(row(id)['path'], isNull);
      expect(captureOpensAt(row(id)), 940);
      expect(captureClosesAt(row(id)), 2060);
    });

    test('defaults to two minutes of padding and treats negative as none', () {
      expect(row(scheduleCapture(s, 's1:la', 'A', 1000, 2000))['pad_s'], padFromSettings);
      expect(row(scheduleCapture(s, 's1:la', 'B', 3000, 4000, padS: -5))['pad_s'], 0);
    });

    test('the same programme twice is one recording', () {
      expect(scheduleCapture(s, 's1:la', 'Show', 1000, 2000), scheduleCapture(s, 's1:la', 'Show', 1000, 2000));
      expect(s.scheduledCaptures(), hasLength(1));
    });

    test('refuses a window that ends before it starts', () {
      expect(() => scheduleCapture(s, 's1:la', 'Show', 2000, 2000), throwsArgumentError);
    });

    test('steps at the exact edges of the padded window', () {
      final c = row(scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 100));
      expect(captureStep(c, 899), CaptureStep.wait);
      expect(captureStep(c, 900), CaptureStep.start);
      expect(captureStep(c, 2099), CaptureStep.start);
      expect(captureStep(c, 2100), CaptureStep.missed);
    });

    test('only a scheduled row can be cancelled', () {
      final a = scheduleCapture(s, 's1:la', 'A', 1000, 2000);
      final b = s.beginCapture('s1:la', 'B', 'x.ts');
      s.cancelCapture(a);
      s.cancelCapture(b);
      expect(s.sql('SELECT id FROM capture').map((r) => r['id']), [b]);
    });

    test('file names survive any programme title', () {
      expect(captureFileName('News: 10/31 "Live"?', 5), 'News 10 31 Live 5.ts');
      expect(captureFileName('///', 5), 'Recording 5.ts');
      expect(captureFileName('x' * 200, 5).length, lessThan(100));
    });
  });

  group('scheduler', () {
    late int now;
    late List<FakeRecorder> made;
    late CaptureScheduler sch;
    FakeRecorder next() => FakeRecorder();
    FakeRecorder Function() factory = next;

    setUp(() {
      now = 0;
      made = [];
      factory = next;
      sch = CaptureScheduler(s, clock: () => now, recorder: (_) {
        final r = factory();
        made.add(r);
        return r;
      });
    });

    // Lets go of the recording lock, which the next test's scheduler needs.
    tearDown(() => sch.stop());

    test('waits for the padded start, then records until the padded end', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 100);
      now = 899;
      await sch.tick();
      expect(made, isEmpty);
      expect(state(id), 'scheduled');

      now = 900;
      await sch.tick();
      expect(state(id), 'recording');
      expect(sch.running, 1);
      expect(row(id)['path'], made.single.path);
      expect(p.dirname(made.single.path!), s.recordingsDir);

      now = 2099;
      await sch.tick();
      expect(made.single.stopped, isFalse);

      now = 2100;
      await sch.tick();
      expect(made.single.stopped, isTrue);
      expect(state(id), 'done');
      expect(sch.running, 0);
      expect(row(id)['end_at'], 2000);
    });

    test('only one copy of Vesper records, and the other takes over when it closes', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      final other = CaptureScheduler(s, clock: () => now, recorder: (_) => FakeRecorder());
      now = 1000;
      await sch.tick();
      expect(sch.holding, isTrue);
      await other.tick();
      expect(other.holding, isFalse, reason: 'the first one records; this one waits');
      expect(state(id), 'recording', reason: 'and does not tidy away a recording that is still going');
      await sch.stop();
      await other.tick();
      expect(other.holding, isTrue);
      await other.stop();
    });

    test('tells the system when the next recording starts, and when none is left', () async {
      final told = <int?>[];
      final watcher = CaptureScheduler(s, clock: () => now, recorder: (_) => FakeRecorder(), onNext: told.add);
      await watcher.tick();
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 60);
      await watcher.tick();
      await watcher.tick();
      s.cancelCapture(id);
      await watcher.tick();
      expect(told, [null, 940, null], reason: 'once per change, with the early start counted');
      await watcher.stop();
    });

    test('never starts one capture twice', () async {
      scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      await sch.tick();
      await Future.wait([sch.tick(), sch.tick()]);
      expect(made, hasLength(1));
    });

    test('a window that passed while closed is failed, not started', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 5000;
      await sch.tick();
      expect(made, isEmpty);
      expect(state(id), 'failed');
    });

    test('joins late when the app opens mid-programme', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1500;
      await sch.tick();
      expect(state(id), 'recording');
    });

    test('a stream that will not start fails and is stopped', () async {
      factory = () => FakeRecorder(starts: false);
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      expect(state(id), 'failed');
      expect(made.single.stopped, isTrue);
      expect(sch.running, 0);
    });

    test('an empty file is a failure even if nothing went wrong', () async {
      factory = () => FakeRecorder(data: false);
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      now = 2000;
      await sch.tick();
      expect(state(id), 'failed');
    });

    test('a stream that dies part way keeps what it got', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      made.single.dead = true;
      now = 1100;
      await sch.tick();
      expect(state(id), 'done');
    });

    test('overlapping programmes record side by side', () async {
      scheduleCapture(s, 's1:la', 'A', 1000, 2000, padS: 0);
      scheduleCapture(s, 's1:la', 'B', 1500, 2500, padS: 0);
      now = 1600;
      await sch.tick();
      expect(sch.running, 2);
      expect(s.recordingsOn(1), 2);
      now = 2100;
      await sch.tick();
      expect(sch.running, 1);
      expect(s.recordingsOn(1), 1);
    });

    test('stop closes running recordings', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      await sch.stop();
      expect(made.single.stopped, isTrue);
      expect(state(id), 'done');
    });

    test('rows left by a closed app are tidied', () {
      s.db.execute("INSERT INTO capture (id, item_id, title, path, start_at, end_at, state) VALUES (1, 's1:la', 'Open window', 'a.ts', 100, 900, 'recording')");
      s.db.execute("INSERT INTO capture (id, item_id, title, path, start_at, end_at, state) VALUES (2, 's1:la', 'Finished', 'b.ts', 100, 200, 'recording')");
      s.db.execute("INSERT INTO capture (id, item_id, title, path, start_at, state) VALUES (3, 's1:la', 'By hand, nothing written', 'c.ts', 100, 'recording')");
      s.sweepCaptures(500, hasData: (path) => path != 'c.ts');
      expect(state(1), 'scheduled');
      expect(row(1)['path'], 'a.ts', reason: 'kept, so the copy that takes over carries on in it');
      expect(state(2), 'done');
      expect(state(3), 'failed');
    });

    test('a copy closing mid-recording hands it over, and the next carries on in the same file', () async {
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000, padS: 0);
      now = 1000;
      await sch.tick();
      final file = made.single.path;
      await sch.handOver();
      expect(state(id), 'recording', reason: 'not called done: it is only changing hands');
      final next = <FakeRecorder>[];
      final taker = CaptureScheduler(s, clock: () => now + 30, recorder: (_) {
        final r = FakeRecorder();
        next.add(r);
        return r;
      });
      await taker.tick();
      expect(state(id), 'recording');
      expect(next.single.path, file);
      await taker.stop();
      expect(state(id), 'done');
    });
  });

  group('clips', () {
    test('a clip is saved finished, kept apart from recordings, and goes in its own folder', () async {
      scheduleCapture(s, 's1:la', 'A show', 1000, 2000, padS: 0);
      final file = await s.clipFilePath('Big moment clip', 5000);
      expect(p.dirname(file), p.join(s.recordingsDir, 'Clips'));
      File(file).writeAsBytesSync([0x47, 1, 2]);
      final id = s.addClip('s1:la', 'Big moment clip', file, 4940, 5000);
      expect(state(id), 'done');
      expect(row(id)['kind'], 'clip');
      expect(s.scheduledCaptures().every((c) => c['kind'] == 'recording'), isTrue);
      expect(s.pendingCaptures().map((c) => c['title']), ['A show'], reason: 'a clip never waits to record');
    });

    test('a library from before clips gains the column, and every row stays a recording', () {
      final old = p.join(dir.path, 'old.db');
      final db = openDb(old, profile: false);
      db.execute("INSERT INTO capture (item_id, title, start_at, state) VALUES ('s1:la', 'Old', 1, 'done')");
      db.execute('ALTER TABLE capture DROP COLUMN kind');
      db.execute('PRAGMA user_version = 10');
      db.close();
      final again = openDb(old, profile: false);
      expect(again.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(11));
      expect(again.select('SELECT kind FROM capture').single['kind'], 'recording');
      again.close();
    });
  });

  group('progress', () {
    test('resumes partway and clears at 92 percent', () {
      s.noteProgress('s1:mx', 60000, 100000);
      expect(s.resumePoint('s1:mx'), 60000);
      s.noteProgress('s1:mx', 91000, 100000);
      expect(s.resumePoint('s1:mx'), 91000);
      s.noteProgress('s1:mx', 92000, 100000);
      expect(s.resumePoint('s1:mx'), 0);
      expect(s.sql("SELECT 1 FROM resume WHERE item_id = 's1:mx'"), isEmpty);
      expect(s.sql("SELECT 1 FROM watched WHERE item_id = 's1:mx'"), hasLength(1));
    });

    test('the first seconds are not a resume point', () {
      s.noteProgress('s1:mx', 3000, 100000);
      expect(s.resumePoint('s1:mx'), 0);
    });

    test('an old row already past the mark starts over', () {
      s.saveResume('s1:mx', 99000, 100000);
      expect(s.resumePoint('s1:mx'), 0);
    });

    test('finds the next episode across a season break, and the end', () {
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:tshow', 1, 'series', 'Show', 'Show', 0)");
      for (final (id, season, number) in [('a', 1, 1), ('b', 1, 2), ('c', 2, 1)]) {
        s.db.execute("INSERT INTO episode (id, show_id, season, number) VALUES (?, 's1:tshow', ?, ?)", [id, season, number]);
      }
      Row0 ep(String id) => s.sql('SELECT * FROM episode WHERE id = ?', [id]).single;
      expect(s.nextEpisode(ep('a'))?['id'], 'b');
      expect(s.nextEpisode(ep('b'))?['id'], 'c');
      expect(s.nextEpisode(ep('c')), isNull);
    });
  });

  group('channels', () {
    setUp(() {
      channel('s1:lb', 2, feed: 'two');
      channel('s1:lc', 3, feed: 'three', hidden: 1);
      channel('s1:ld', 4, feed: 'one', quality: 'FHD');
      channel('s1:le', 5, feed: 'one', quality: 'SD');
    });

    test('zapping skips hidden channels and stops at the ends', () {
      expect(s.neighbourChannel('s1:lb', 1), 's1:ld');
      expect(s.neighbourChannel('s1:ld', -1), 's1:lb');
      expect(s.neighbourChannel('s1:la', -1), isNull);
    });

    test('finds by number or name, and a wildcard is taken literally', () {
      expect(s.pickChannels('4').map((r) => r['id']).first, 's1:ld');
      expect(s.pickChannels('Title s1:lb').map((r) => r['id']), ['s1:lb']);
      expect(s.pickChannels('%'), isEmpty);
    });

    test('tries feeds best first, once each, then runs out', () async {
      final tried = {'s1:la'};
      expect((await s.fallbackFeed('s1:la', tried))?.itemId, 's1:ld');
      expect((await s.fallbackFeed('s1:la', tried))?.itemId, 's1:le');
      expect(await s.fallbackFeed('s1:la', tried), isNull);
    });

    test('a quiet open leaves watch history alone', () async {
      await s.playQuietly('s1:lb');
      expect(s.sql("SELECT 1 FROM watched WHERE item_id = 's1:lb'"), isEmpty);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:lb', 7)");
      await s.playQuietly('s1:lb');
      expect(s.sql("SELECT at FROM watched WHERE item_id = 's1:lb'").single['at'], 7);
    });

    test('the guide pages through its tabs and finds the current channel', () {
      expect(s.overlayCount(0), 4);
      expect(s.overlayPage(0, 2, 2).map((r) => r['id']), ['s1:ld', 's1:le']);
      expect(s.overlayIndex('s1:ld'), 2);
      s.toggleStar('s1:lb');
      expect(s.overlayCount(1), 1);
    });

    test('Multi remembers tiles and survives a damaged preference', () {
      s.saveMulti(4, 2, {0: 's1:la', 2: 's1:lb'});
      final m = s.loadMulti();
      expect(m.layout, 4);
      expect(m.sound, 2);
      expect(m.tiles, {0: 's1:la', 2: 's1:lb'});
      s.setPref('multi.tiles', 'not json');
      expect(s.loadMulti().tiles, isEmpty);
    });
  });

  group('fast HLS start', () {
    final base = Uri.parse('https://cdn.test/show/master.m3u8?token=x');
    const three = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2"
low/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2"
high/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2"
mid/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=64000,CODECS="mp4a.40.2"
audio/index.m3u8
''';

    test('a media playlist is not a master', () {
      expect(parseMaster('#EXTM3U\n#EXTINF:6,\nseg1.ts\n', base), isNull);
      expect(parseMaster('garbage', base), isNull);
    });

    test('picks the highest video variant and resolves its address', () {
      final m = parseMaster(three, base)!;
      expect(m.variants, hasLength(4));
      expect(m.choose(live: true)?.url, 'https://cdn.test/show/high/index.m3u8');
    });

    test('never picks an audio-only variant', () {
      expect(parseMaster(three, base)!.variants.last.hasVideo, isFalse);
      expect(parseMaster(three, base)!.choose(live: true, maxHeight: 200)?.height, 360);
    });

    test('tiles cap at their height and a pinned height wins', () {
      final m = parseMaster(three, base)!;
      expect(m.choose(live: true, maxHeight: 720)?.height, 720);
      expect(m.choose(live: true, pinned: 360)?.height, 360);
    });

    test('a short list opens as it is', () {
      const two = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1x360\na.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1x720\nb.m3u8\n';
      expect(parseMaster(two, base)!.choose(live: true), isNull);
    });

    test('separately carried audio keeps the master', () {
      const m = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",DEFAULT=YES,URI="audio.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1x360,AUDIO="aud"
a.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1x720,AUDIO="aud"
b.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3,RESOLUTION=1x1080,AUDIO="aud"
c.m3u8
''';
      expect(parseMaster(m, base)!.choose(live: true), isNull);
    });

    test('audio inside the variant still takes the shortcut on live, not on a film', () {
      const m = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Main",DEFAULT=YES
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Alt",DEFAULT=NO,URI="alt.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1x360,AUDIO="aud"
a.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1x720,AUDIO="aud"
b.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3,RESOLUTION=1x1080,AUDIO="aud"
c.m3u8
''';
      final master = parseMaster(m, base)!;
      expect(master.choose(live: true)?.height, 1080);
      expect(master.choose(live: false), isNull);
    });

    test('labels never carry an address', () {
      for (final v in parseMaster(three, base)!.variants) {
        expect(v.label, isNot(contains('/')));
        expect(v.label, isNot(contains('token')));
      }
    });

    test('only third-party playlists are probed', () {
      expect(hlsWorthProbing('https://cdn.test/a/master.m3u8'), isTrue);
      expect(hlsWorthProbing('https://cdn.test/a/master.m3u8#movie.mp4'), isTrue);
      expect(hlsWorthProbing('http://host/live/user/secret/123.m3u8'), isFalse);
      expect(hlsWorthProbing('http://host/live/user/secret/123.ts'), isFalse);
      expect(hlsWorthProbing('rtmp://host/a.m3u8'), isFalse);
    });
  });

  group('live position', () {
    test('reads the range around playback, whichever order mpv lists them', () {
      const j = '{"cache-end":90.5,"seekable-ranges":[{"start":80.0,"end":90.5},{"start":10.000000,"end":40.000000}]}';
      expect(cacheSpan(j, 20), (10.0, 40.0));
      expect(cacheSpan(j, 85), (80.0, 90.5));
    });

    test('anything unreadable is simply unknown', () {
      expect(cacheSpan('', 0), isNull);
      expect(cacheSpan('{}', 0), isNull);
      expect(cacheSpan('{"seekable-ranges":[]}', 0), isNull);
      expect(cacheSpan('{"seekable-ranges":[{"start":"x"}]}', 0), isNull);
    });

    test('buffer sizes are named, with a safe default', () {
      expect(BufferSize.named('large'), BufferSize.large);
      expect(BufferSize.named(null), BufferSize.standard);
      expect(BufferSize.named('nonsense'), BufferSize.standard);
    });
  });

  group('stats', () {
    test('show plain values and admit what is not known', () {
      final rows = Map.fromEntries(const StreamStats(width: 1920, height: 1080, fps: 29.97, hardware: 'd3d11va', bitrate: 5200000, reconnects: 2).rows().map((r) => MapEntry(r.$1, r.$2)));
      expect(rows['Resolution'], '1920 x 1080');
      expect(rows['Frame rate'], '29.97 fps');
      expect(rows['Hardware decoding'], 'On (d3d11va)');
      expect(rows['Bitrate'], '5.2 Mbps');
      expect(rows['Reconnects'], '2');
      expect(rows['Dropped frames'], 'Not known yet');
    });
  });

  group('why it will not play', () {
    const ok = ProviderCheck(answered: true, status: 200);

    test('walks from the connection outward', () {
      expect(explainFailure(internet: false, provider: ok).title, 'No internet connection');
      expect(explainFailure(internet: true, provider: const ProviderCheck()).title, 'Your provider is not answering');
      expect(explainFailure(internet: true, provider: ok).title, 'This channel is not sending video');
    });

    test('names an inactive account before anything about limits', () {
      final d = explainFailure(internet: true, provider: const ProviderCheck(answered: true, accountActive: false, activeStreams: 9, maxStreams: 1));
      expect(d.title, 'Your account is not active');
    });

    test('spots a full account from the provider or from this PC', () {
      final a = explainFailure(internet: true, provider: const ProviderCheck(answered: true, status: 200, activeStreams: 2, maxStreams: 2));
      expect(a.title, contains('stream limit'));
      expect(a.body, contains('allows 2'));
      expect(explainFailure(internet: true, provider: ok, inUseHere: 1, limit: 1).title, contains('stream limit'));
      expect(explainFailure(internet: true, provider: ok, inUseHere: 0, limit: 1).title, isNot(contains('stream limit')));
    });

    test('reads the usual refusals', () {
      String title(int code) => explainFailure(internet: true, provider: ProviderCheck(answered: true, status: code)).title;
      expect(title(509), contains('stream limit'));
      expect(title(401), 'The provider refused this stream');
      expect(title(403), 'The provider blocked this stream');
      expect(explainFailure(internet: true, provider: const ProviderCheck(answered: true, status: 403)).body, contains('VPN'));
      expect(title(451), 'Not available in your country');
      expect(title(404), 'This channel is gone');
      expect(title(500), 'Your provider is having trouble');
    });

    test('never puts an address in the words on screen', () async {
      const secret = 'http://host/live/user/hunter2/1.ts';
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, url, seen_at) VALUES ('s1:lz', 1, 'live', 'Z', 'Z', ?, 0)", [secret]);
      // The reachability check stays on this machine during the test.
      final d = await IOOverrides.runZoned(
        () => s.diagnose(Playable(secret, true, 'Z', itemId: 's1:lz')),
        socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) => throw const SocketException('offline'),
      );
      expect('${d.title} ${d.body}', isNot(contains('hunter2')));
      expect('${d.title} ${d.body}', isNot(contains('http')));
    });
  });
}

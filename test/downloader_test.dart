import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_download_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/downloads/downloader.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', poster: 'https://image.example.test/p.jpg', releaseInfo: '2025');
const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', releaseInfo: '2026-');
const _ep = MetaVideo(id: 'tt9100001:1:2', title: 'Second Light', season: 1, episode: 2);
const _link = 'https://cdn.example.test/s/4k-token';
final _bytes = List<int>.generate(300000, (i) => i % 251);

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Map<String, Object> _streams({String name = '[TB⚡] Test 4K', String url = _link}) => {
  'streams': [
    {
      'name': name,
      'description': 'Glass.Orchard.2025.2160p.WEB-DL\n💾 14.2 GB',
      'url': url,
      'behaviorHints': {'bingeGroup': 'test|4k', 'filename': 'Glass.Orchard.2025.2160p.mkv', 'videoSize': _bytes.length},
    },
  ],
};

/// Serves [_bytes] at [_link], honouring a Range, and can drop part way once.
class _Files extends http.BaseClient {
  final ranges = <String?>[];
  int? dropAfter;
  int status = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final range = request.headers['range'];
    ranges.add(range);
    if (status != 0) return http.StreamedResponse(const Stream.empty(), status);
    if (request.url.path.endsWith('.srt')) return http.StreamedResponse(Stream.value('1\n00:00:01,000 --> 00:00:02,000\nHi\n'.codeUnits), 200);
    final from = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
    final body = _bytes.sublist(from);
    final drop = dropAfter;
    dropAfter = null;
    Stream<List<int>> chunks() async* {
      for (var i = 0; i < body.length; i += 20000) {
        if (drop != null && i >= drop) throw const SocketException('dropped');
        yield body.sublist(i, i + 20000 > body.length ? body.length : i + 20000);
        await Future<void>.delayed(Duration.zero);
      }
    }

    return http.StreamedResponse(
      chunks(),
      range == null ? 200 : 206,
      contentLength: body.length,
      headers: {if (range != null) 'content-range': 'bytes $from-${_bytes.length - 1}/${_bytes.length}'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  late _Files files;
  late Map<String, Object> answer;
  late String root;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    clearStreamCache();
    answer = _streams();
    addonHttp = MockClient((r) async {
      if (r.url.path.endsWith('/manifest.json')) return _json(fakeStreamManifest);
      if (r.url.path.contains('/stream/')) return _json(answer);
      return _json({'meta': null});
    });
    files = _Files();
    downloadHttp = () => files;
    downloadFreeSpace = (_) async => 1 << 40;
    downloadRetries = const [Duration(milliseconds: 10), Duration(milliseconds: 10)];
    dir = Directory.systemTemp.createTempSync('vdl');
    root = p.join(dir.path, 'Downloads');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    await s.addAddon('https://s.example.test/k/manifest.json');
    s.setWatchPref(downloadFolderPref, root);
  });
  tearDown(() {
    Downloader.of(s).dispose();
    s.dispose();
    addonHttp = null;
    downloadHttp = http.Client.new;
    dir.deleteSync(recursive: true);
  });

  Future<WatchStream> stream() async {
    var groups = const <StreamGroup>[];
    await s.loadStreams('movie', 'tt9000001', (g) => groups = g);
    return groups.expand((g) => g.streams).single;
  }

  Future<WatchDownload> until(String videoId, bool Function(WatchDownload d) ok, {String type = 'movie', String id = 'tt9000001'}) async {
    for (var i = 0; i < 400; i++) {
      final d = s.downloadOf(type, id, videoId);
      if (d != null && ok(d)) return d;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('the download never got there: ${s.downloadOf(type, id, videoId)?.state}');
  }

  test('a chosen stream downloads to Movies, in a folder named with the year, and its link is kept nowhere', () async {
    expect(Downloader.of(s).add(newDownload(_film), stream: await stream()), isTrue);
    final d = await until('tt9000001', (d) => d.done);
    final file = File(p.join(root, 'Movies', 'The Glass Orchard (2025)', 'The Glass Orchard (2025).mkv'));
    expect(d.path, file.path);
    expect(file.readAsBytesSync(), _bytes);
    expect(File('${file.path}.part').existsSync(), isFalse);
    expect(d.size, _bytes.length);
    expect(d.quality, 2160);
    expect(d.fileName, 'Glass.Orchard.2025.2160p.mkv');
    final row = s.sql('SELECT * FROM me.watch_download').single;
    expect(row.values.whereType<String>().where((v) => v.contains('token')), isEmpty, reason: 'the link holds the debrid key');
    expect(s.keptDownload('movie', 'tt9000001', 'tt9000001')?.path, file.path);
    expect(Downloader.of(s).add(newDownload(_film), stream: await stream()), isFalse, reason: 'kept once');
  });

  test('a dropped connection carries on from the bytes already on disk', () async {
    files.dropAfter = 100000;
    Downloader.of(s).add(newDownload(_film), stream: await stream());
    final d = await until('tt9000001', (d) => d.done);
    expect(File(d.path!).readAsBytesSync(), _bytes);
    expect(files.ranges, [null, 'bytes=100000-']);
  });

  test('after a restart it finds the same file through the addon and carries on', () async {
    final part = File(p.join(root, 'Movies', 'The Glass Orchard (2025)', 'The Glass Orchard (2025).mkv.part'))..createSync(recursive: true);
    part.writeAsBytesSync(_bytes.sublist(0, 120000));
    final picked = newDownload(_film, stream: await stream());
    s.queueDownload(picked);
    s.updateDownload(s.downloadOf('movie', 'tt9000001', 'tt9000001')!, state: DownloadState.downloading, got: 120000, path: part.path.replaceFirst('.part', ''));
    Downloader.of(s).start();
    final d = await until('tt9000001', (d) => d.done);
    expect(File(d.path!).readAsBytesSync(), _bytes);
    expect(files.ranges, ['bytes=120000-']);
  });

  test('with no stream chosen it takes the ready one Play would, under the download quality', () async {
    Downloader.of(s).add(newDownload(_film));
    expect((await until('tt9000001', (d) => d.done)).quality, 2160);
    s.setWatchPref(downloadQualityPref, '1080');
    Downloader.of(s).add(newDownload(_show, v: _ep));
    final ep = await until('tt9100001:1:2', (d) => d.state == DownloadState.failed, type: 'series', id: 'tt9100001');
    expect(ep.problem, downloadNoStream, reason: 'only a 4K file is ready, over the 1080p cap');
  });

  test('an episode lands in its show and season folder', () async {
    Downloader.of(s).add(newDownload(_show, v: _ep));
    final d = await until('tt9100001:1:2', (d) => d.done, type: 'series', id: 'tt9100001');
    expect(d.path, p.join(root, 'Series', 'Northbound (2026)', 'Season 01', 'Northbound - S01E02 - Second Light.mkv'));
    expect(d.episodeLabel, 'S1 E2');
  });

  test('not enough space says so before anything downloads', () async {
    downloadFreeSpace = (_) async => 1000;
    Downloader.of(s).add(newDownload(_film), stream: await stream());
    expect((await until('tt9000001', (d) => d.state == DownloadState.failed)).problem, downloadNoSpace);
    expect(files.ranges, isEmpty);
  });

  test('a link the service refuses is looked up once more, then says so', () async {
    files.status = 403;
    Downloader.of(s).add(newDownload(_film), stream: await stream());
    expect((await until('tt9000001', (d) => d.state == DownloadState.failed)).problem, downloadRefused);
    expect(files.ranges, hasLength(2));
  });

  test('a stream the service still has to fetch never downloads', () async {
    answer = _streams(name: '[RD download] Test 4K');
    expect(Downloader.of(s).add(newDownload(_film), stream: await stream()), isFalse);
    expect(s.downloads(), isEmpty);
  });

  test('pause stops it where it is, and resume finishes it', () async {
    final dl = Downloader.of(s);
    dl.add(newDownload(_film), stream: await stream());
    await until('tt9000001', (d) => d.state == DownloadState.downloading);
    dl.pause(s.downloadOf('movie', 'tt9000001', 'tt9000001')!);
    expect(s.downloadOf('movie', 'tt9000001', 'tt9000001')!.state, DownloadState.paused);
    dl.resume(s.downloadOf('movie', 'tt9000001', 'tt9000001')!);
    expect(File((await until('tt9000001', (d) => d.done)).path!).readAsBytesSync(), _bytes);
  });

  test('remove deletes the file, its subtitles and the folders left empty', () async {
    Downloader.of(s).add(newDownload(_film), stream: await stream());
    final d = await until('tt9000001', (d) => d.done);
    File('${d.path!.replaceFirst('.mkv', '')}.en.srt').writeAsStringSync('1');
    await Downloader.of(s).remove(d);
    expect(s.downloads(), isEmpty);
    expect(Directory(p.join(root, 'Movies')).existsSync(), isFalse);
    expect(Directory(root).existsSync(), isTrue, reason: 'the download folder itself stays');
  });

  test('subtitles from the addons are saved beside the file, named the way Plex reads them', () async {
    addonHttp = MockClient((r) async {
      if (r.url.host == 'subs.example.test' && r.url.path.endsWith('/manifest.json')) {
        return _json({'id': 'test.vesper.subs', 'version': '1.0.0', 'name': 'Test Subs', 'types': ['movie'], 'idPrefixes': ['tt'], 'catalogs': [], 'resources': ['subtitles']});
      }
      if (r.url.path.contains('/subtitles/')) {
        return _json({
          'subtitles': [
            {'id': '1', 'url': 'https://files.example.test/en.srt', 'lang': 'eng'},
            {'id': '2', 'url': 'https://files.example.test/fr.srt', 'lang': 'fre'},
          ],
        });
      }
      if (r.url.path.endsWith('/manifest.json')) return _json(fakeStreamManifest);
      return _json(r.url.path.contains('/stream/') ? answer : {'meta': null});
    });
    await s.addAddon('https://subs.example.test/k/manifest.json');
    Downloader.of(s).add(newDownload(_film), stream: await stream());
    final d = await until('tt9000001', (d) => d.done);
    final srt = File('${d.path!.replaceFirst('.mkv', '')}.en.srt');
    for (var i = 0; i < 100 && !srt.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(srt.readAsStringSync(), contains('Hi'));
    expect(File('${d.path!.replaceFirst('.mkv', '')}.fr.srt').existsSync(), isFalse, reason: 'only the wanted language and English');
  });

  test('make room as you watch: a watched episode goes and the next one comes', () async {
    s.setWatchPref(downloadSwapPref, '1');
    final dl = Downloader.of(s)..add(newDownload(_show, v: _ep));
    final d = await until('tt9100001:1:2', (d) => d.done, type: 'series', id: 'tt9100001');
    s.db.execute("INSERT INTO me.watch_up_next (type, id, after_id, video_id, checked_at) VALUES ('series', 'tt9100001', 'tt9100001:1:2', 'tt9100001:1:3', 0)");
    s.markWatched(_show, [('tt9100001:1:2', 'S1 E2')]);
    dl.makeRoom();
    await until('tt9100001:1:3', (d) => d.done, type: 'series', id: 'tt9100001');
    expect(s.downloadOf('series', 'tt9100001', 'tt9100001:1:2'), isNull);
    expect(File(d.path!).existsSync(), isFalse);
    expect(s.downloadOf('series', 'tt9100001', 'tt9100001:1:3')!.path, endsWith('Northbound - S01E03.mkv'));
  });

  test('an episode downloaded after it was watched stays, to see again', () async {
    s.setWatchPref(downloadSwapPref, '1');
    s.markWatched(_show, [('tt9100001:1:2', 'S1 E2')], before: 1000);
    final dl = Downloader.of(s)..add(newDownload(_show, v: _ep));
    await until('tt9100001:1:2', (d) => d.done, type: 'series', id: 'tt9100001');
    dl.makeRoom();
    expect(s.downloadOf('series', 'tt9100001', 'tt9100001:1:2')?.done, isTrue);
  });

  test('kids keep no downloads', () async {
    s.setPin('1234');
    s.switchProfile(s.createProfile('Bea', kids: true)!);
    expect(Downloader.of(s).add(newDownload(_film)), isFalse);
    expect(s.downloads(), isEmpty);
  });
}

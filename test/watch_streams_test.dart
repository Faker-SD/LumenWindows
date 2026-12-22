import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/streams.dart';

// Shaped like what AIOStreams and Torrentio send, with made-up names.
const _reply = {
  'streams': [
    {
      'name': '[TB⚡] AIOStreams\n4K HDR',
      'description': 'Northbound.S01E03.2160p.WEB-DL.DDP5.1.HDR\n💾 14.2 GB 🔊 DD+ 5.1\n🌐 English',
      'url': 'https://cdn.example.test/dl/secret-token/file.mkv',
      'behaviorHints': {
        'bingeGroup': 'aio|TB|2160p|HDR|WEB-DL',
        'filename': 'Northbound.S01E03.2160p.WEB-DL.DDP5.1.HDR.mkv',
        'videoSize': 15247031091,
        'proxyHeaders': {
          'request': {'User-Agent': 'Test/1.0'},
        },
      },
    },
    {
      'name': '[RD+] Torrentio\n1080p',
      'title': 'Northbound S01E03 1080p WEB h264\n👤 54 💾 3.1 GB ⚙️ ThePirateRelease',
      'url': 'https://cdn.example.test/rd/another-token',
    },
    {
      'name': '[RD download] Torrentio\n720p',
      'title': 'Northbound S01E03 720p WEB x264\n💾 1.1 GB',
      'url': 'https://cdn.example.test/rd/not-cached',
    },
    {
      'name': 'Torrentio\n480p',
      'title': 'Northbound S01E03 480p\n💾 400 MB',
      'infoHash': 'abcdef0123456789abcdef0123456789abcdef01',
      'fileIdx': 2,
    },
    {
      'name': '[❌] AIOStreams',
      'description': 'Comet failed to answer',
      'externalUrl': 'https://github.com/Viren070/AIOStreams',
    },
    {'name': 'Broken, no source'},
    'not a map',
  ],
};

void main() {
  group('preferences', preferences);
  test('reads every kind of stream, and drops what cannot be one', () {
    final all = parseStreams(_reply, addonId: 7, addonName: 'Duck Streams');
    expect(all, hasLength(5));
    final tb = all.first;
    expect(tb.addonId, 7);
    expect(tb.addonName, 'Duck Streams');
    expect(tb.playable, isTrue);
    expect(tb.quality, 2160);
    expect(tb.hdr, isTrue);
    expect(tb.instant, isTrue);
    expect(tb.sizeBytes, 15247031091);
    expect(tb.bingeGroup, 'aio|TB|2160p|HDR|WEB-DL');
    expect(tb.filename, 'Northbound.S01E03.2160p.WEB-DL.DDP5.1.HDR.mkv');
    expect(tb.headers, {'User-Agent': 'Test/1.0'});
    expect(tb.lines.first, 'Northbound.S01E03.2160p.WEB-DL.DDP5.1.HDR');

    final rd = all[1];
    expect(rd.quality, 1080);
    expect(rd.instant, isTrue, reason: '[RD+] means Real-Debrid has it');
    expect(rd.sizeBytes, closeTo(3.1 * 1024 * 1024 * 1024, 1e7));
    expect(rd.releaseGroup, 'ThePirateRelease');

    expect(all[2].instant, isFalse, reason: 'download means it is not ready');
    expect(all[3].playable, isFalse);
    expect(all[3].needsTorrent, isTrue);
    expect(all[3].sizeBytes, 400 * 1024 * 1024);
    expect(all[4].junk, isTrue, reason: 'an error dressed as a stream');
  });

  test('the url never shows in what a stream says about itself', () {
    for (final s in parseStreams(_reply, addonId: 1, addonName: 'A')) {
      expect('${s.label} ${s.lines.join(' ')} $s', isNot(contains('secret-token')));
      expect('$s', isNot(contains('cdn.example.test')));
    }
  });

  test('best instant puts ready, sharp, then big first, and torrents and junk last', () {
    final all = parseStreams(_reply, addonId: 1, addonName: 'A');
    final sorted = rankStreams(all);
    expect(sorted.map((s) => s.quality), [2160, 1080, 720, 480, null]);
    expect(rankStreams(all, maxQuality: 1080).first.quality, 1080, reason: 'a TV that tops out at 1080p');
    expect(bestStream(all)!.quality, 2160);
    expect(bestStream(all, maxQuality: 720), isNull, reason: 'nothing instant at or under 720p');
  });

  test('same as last time finds the same release by group and name', () {
    final all = parseStreams(_reply, addonId: 1, addonName: 'A');
    final pick = StreamPick.of(all[1]);
    expect(pick.find(all), same(all[1]));
    expect(StreamPick.fromJson(pick.toJson()).find(all), same(all[1]));
    expect(pick.toJson().toString(), isNot(contains('token')), reason: 'a pick never keeps the link');
    final byGroup = StreamPick.of(all.first);
    expect(byGroup.find(all.skip(1).toList()), isNull);
  });

  test('bad replies give nothing, never throw', () {
    for (final bad in <Object?>[null, 3, 'x', {}, {'streams': 'no'}]) {
      expect(parseStreams(bad, addonId: 1, addonName: 'A'), isEmpty);
    }
  });
}

WatchStream _one(String name, String desc, {String url = 'https://cdn.example.test/x', int? size}) =>
    parseStreams({
      'streams': [
        {'name': name, 'description': desc, 'url': url, 'behaviorHints': {'videoSize': ?size}},
      ],
    }, addonId: 1, addonName: 'A').single;

void preferences() {
  final big4k = _one('[TB+] A 4K', 'Film.2160p.WEB\n💾 20 GB\n🌐 English');
  final small4k = _one('[TB+] A 4K', 'Film.2160p.WEB.x265\n💾 9 GB\n🌐 English');
  final hd = _one('[TB+] A 1080p', 'Film.1080p.WEB\n💾 4 GB\n🇪🇸 Spanish');
  final cam = _one('[TB+] A 1080p', 'Film.2026.HDCAM.1080p\n💾 6 GB');
  final ts = _one('[TB+] A 720p', 'Film.2026.TS.720p\n💾 1 GB');
  final all = [ts, cam, hd, small4k, big4k];

  test('plain ranking is unchanged when no preferences are given', () {
    expect(rankStreams(all).first, same(big4k));
    expect(bestStream(all), same(big4k));
  });

  test('best quality up to holds autoplay at or under the choice', () {
    expect(bestStream(all, prefs: const StreamPrefs(maxQuality: 1080, skipCam: false)), isIn([hd, cam]));
    expect(bestStream(all, prefs: const StreamPrefs(maxQuality: 720, skipCam: false)), same(ts));
  });

  test('CAM and screener copies are spotted and skipped by default', () {
    expect(cam.cam, isTrue);
    expect(ts.cam, isTrue, reason: 'TS in capitals is a telesync');
    expect(hd.cam, isFalse);
    expect(_one('A', 'Film.2026.1080p\nfile.ts').cam, isFalse, reason: 'a .ts file name is not a telesync');
    expect(const StreamPrefs().skipCam, isTrue);
    expect(bestStream(all, prefs: const StreamPrefs(maxQuality: 1080)), same(hd));
    expect(bestStream([cam, ts], prefs: const StreamPrefs()), isNull, reason: 'only copies left');
    expect(rankStreams(all, prefs: const StreamPrefs()).skip(3), unorderedEquals([cam, ts]), reason: 'copies sink to the end');
  });

  test('the audio language is read from what a stream says', () {
    expect(hd.languages, ['Spanish']);
    expect(big4k.languages, ['English']);
    expect(cam.languages, isEmpty);
    expect(bestStream(all, prefs: const StreamPrefs(language: 'Spanish')), same(hd));
    expect(bestStream(all, prefs: const StreamPrefs(language: 'English')), same(big4k));
    expect(rankStreams([hd, cam], prefs: const StreamPrefs(language: 'English', skipCam: false)).first, same(cam), reason: 'a stream that names no language is likely English');
  });

  test('prefer smaller files picks the smaller of the same quality', () {
    expect(bestStream(all, prefs: const StreamPrefs(smaller: true)), same(small4k));
    expect(bestStream(all, prefs: const StreamPrefs()), same(big4k));
  });

  test('read from saved settings, with plain defaults', () {
    final saved = {StreamPrefs.maxKey: '1080', StreamPrefs.languageKey: 'French', StreamPrefs.camKey: '0', StreamPrefs.smallerKey: '1'};
    final p = StreamPrefs.read((k) => saved[k]);
    expect([p.maxQuality, p.language, p.skipCam, p.smaller], [1080, 'French', false, true]);
    final d = StreamPrefs.read((_) => null);
    expect([d.maxQuality, d.language, d.skipCam, d.smaller], [2160, null, true, false]);
  });

  test('sorting by quality or size, and filters', () {
    expect(sortStreams(all, StreamSort.size).first, same(big4k));
    expect(sortStreams(all, StreamSort.quality).take(2), [big4k, small4k]);
    expect(sortStreams(all, StreamSort.quality).last, same(ts));
    expect(all.where(const StreamFilter(quality: {2160}).keep), unorderedEquals([big4k, small4k]));
    expect(all.where(const StreamFilter(quality: {1080}).keep), unorderedEquals([hd, cam]));
    final hdr = _one('[TB+] A', 'Film.2160p.HDR');
    final waiting = _one('[RD download] A', 'Film.2160p.HDR');
    expect([hdr, waiting, hd].where(const StreamFilter(hdr: true, instant: true).keep), [hdr]);
    expect(const StreamFilter().isEmpty, isTrue);
  });

  test('a locked source (a premium one not paid for) goes after the rest', () {
    final shut = _one('Leaf (Strong) \u{1F512}', 'Film.1080p');
    final open = _one('Leaf', 'Film.720p');
    expect(rankStreams([shut, open]), [open, shut]);
    expect(sortStreams([shut, open], StreamSort.quality), [open, shut]);
  });
}

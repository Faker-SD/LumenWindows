import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/downloads/download_pick.dart';
import 'package:vesper/core/downloads/downloader.dart' show canDownload;

const _gb = 1024 * 1024 * 1024;

/// A ready stream of [q] and [gb], named [name].
Map<String, Object> _s(String name, int q, double gb, {bool ready = true, String lang = ''}) => {
  'name': ready ? '[RD+] Test ${q}p' : 'Test ${q}p',
  'description': '$name.${q}p $lang',
  'url': 'https://cdn.example.test/$name-$q',
  'behaviorHints': {'filename': '$name.${q}p.mkv', 'videoSize': (gb * _gb).round()},
};

WatchStream? _pick(List<Map<String, Object>> streams, {StreamPrefs prefs = const StreamPrefs(), bool episode = false}) =>
    smartDownloadStream(parseStreams({'streams': streams}, addonId: 1, addonName: 'Test'), prefs, can: canDownload, episode: episode);

void main() {
  test('a film takes a lean 1080p, not the 4K or the biggest 1080p', () {
    final s = _pick([_s('Big.4K', 2160, 58), _s('Fat', 1080, 14.2), _s('Lean.x265', 1080, 3.4), _s('Mid', 1080, 6.1), _s('Small', 720, 2.2)]);
    expect(s?.filename, 'Lean.x265.1080p.mkv');
  });

  test('a starved encode far below the others is passed over', () {
    final s = _pick([_s('Tiny', 1080, 0.4), _s('Lean', 1080, 2.9), _s('Mid', 1080, 4.0), _s('Big', 1080, 9)]);
    expect(s?.filename, 'Lean.1080p.mkv');
  });

  test('1080p unless even its leanest file takes real room: over 4 GB an episode, 10 GB a film', () {
    expect(_pick([_s('Dark', 1080, 2.6), _s('Dark', 720, 0.9)], episode: true)?.quality, 1080, reason: '720p looked soft on Dark');
    expect(_pick([_s('Ep', 1080, 1.4), _s('Ep', 720, 0.35)], episode: true)?.quality, 1080, reason: 'an anime episode at 1080p is small enough');
    expect(_pick([_s('Huge', 1080, 6.5), _s('Huge', 720, 1.8)], episode: true)?.quality, 720);
    expect(_pick([_s('Film', 1080, 8.5), _s('Film', 720, 3.0)])?.quality, 1080, reason: 'a film has more room');
    expect(_pick([_s('Film', 1080, 14), _s('Film', 720, 4.0)])?.quality, 720);
  });

  test('a remux only when nothing else is ready', () {
    expect(_pick([_s('Film.REMUX', 1080, 2.0), _s('Film.WEB', 1080, 4.0)])?.filename, 'Film.WEB.1080p.mkv');
    expect(_pick([_s('Film.REMUX', 1080, 30)])?.filename, 'Film.REMUX.1080p.mkv');
  });

  test('4K only when it is all that is ready, and never one still to fetch', () {
    expect(_pick([_s('Big', 2160, 40), _s('Wait', 1080, 3, ready: false)])?.quality, 2160);
    expect(_pick([_s('Wait', 1080, 3, ready: false)]), isNull);
  });

  test('in the preferred audio language when such a file is ready', () {
    final s = _pick([_s('Dub', 1080, 2.0, lang: 'English'), _s('Orig', 1080, 3.0, lang: 'German')], prefs: const StreamPrefs(language: 'German'));
    expect(s?.filename, 'Orig.1080p.mkv');
  });
}

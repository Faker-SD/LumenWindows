import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/watch_subtitles.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// Subtitles from addons, and which tracks the Movies & Shows player turns on.

AddonSubtitle _sub(String id, String lang, {String? label, int addon = 1}) =>
    AddonSubtitle(id: id, url: 'https://subs.example.test/file/$id', lang: lang, addonId: addon, addonName: 'Test Subs', label: label);

const subsManifest = {
  'id': 'test.vesper.subs',
  'version': '1.0.0',
  'name': 'Test Subs',
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'catalogs': [],
  'resources': ['subtitles'],
};

void main() {
  group('reading', () {
    test('keeps subtitles that have a link, with the language in small letters', () {
      final list = parseSubtitles({
        'subtitles': [
          {'id': '1', 'url': 'https://subs.example.test/1', 'lang': 'ENG'},
          {'id': '2', 'lang': 'fre'},
          {'id': '5', 'url': 'file:///etc/passwd', 'lang': 'eng'},
          {'url': 'https://subs.example.test/4', 'label': 'Northbound.S01E01.WEB-FLUX'},
        ],
      }, addonId: 7, addonName: 'Test Subs');
      expect(list.map((s) => s.id), ['1', '3'], reason: 'one with no id goes by its place');
      expect(list.first.lang, 'eng');
      expect(list.last.label, 'Northbound.S01E01.WEB-FLUX');
      expect(list.last.lang, 'und');
      expect(list.first.key, 'addon:7:1');
    });

    test('the path carries what the stream knows about its file', () {
      expect(subtitlesPath('series', 'tt1:1:2'), 'subtitles/series/tt1%3A1%3A2.json');
      expect(subtitlesPath('movie', 'tt1', filename: 'A Film (2025).mkv', size: 1234), 'subtitles/movie/tt1/videoSize=1234&filename=A%20Film%20(2025).mkv.json');
    });

    test('language codes subtitle addons use', () {
      expect(languageName('eng'), 'English');
      expect(languageName('fre'), 'French');
      expect(languageName('pob'), 'Portuguese');
      expect(languageName('jpn'), 'Japanese');
      expect(languageName('tha'), 'THA', reason: 'one Vesper has no name for');
    });
  });

  group('ranking', () {
    test('a subtitle named like the release comes first', () {
      final ranked = rankSubtitles([
        _sub('a', 'eng', label: 'Northbound.S01E01.720p.HDTV-OTHER'),
        _sub('b', 'eng', label: 'Northbound.S01E01.1080p.WEB-DL-FLUX'),
        _sub('c', 'eng'),
      ], release: 'Northbound.S01E01.1080p.WEB-DL.DDP5.1.H.264-FLUX.mkv');
      expect(ranked.map((s) => s.id), ['b', 'a', 'c']);
    });

    test('a subtitle matches the file only when it names its release group and more', () {
      const release = 'Northbound.S01E01.1080p.WEB-DL.DDP5.1.H.264-FLUX.mkv';
      expect(matchesRelease(_sub('b', 'eng', label: 'Northbound.S01E01.1080p.WEB-DL-FLUX'), release), isTrue);
      expect(matchesRelease(_sub('a', 'eng', label: 'Northbound.S01E01.720p.HDTV-OTHER'), release), isFalse);
      expect(matchesRelease(_sub('w', 'eng', label: 'Northbound.S01E01.1080p.WEB-DL'), release), isFalse, reason: 'another group may time it differently');
      expect(matchesRelease(_sub('f', 'eng', label: 'FLUX'), release), isFalse, reason: 'the group alone is not enough');
      expect(matchesRelease(_sub('b', 'eng', label: 'Northbound.S01E01.1080p.WEB-DL-FLUX'), null), isFalse);
      final g = groupSubtitles([_sub('a', 'eng', label: 'Northbound.S01E01.720p.HDTV-OTHER'), _sub('b', 'eng', label: 'Northbound.S01E01.1080p.WEB-DL-FLUX')], release: release);
      expect(g.single.matches, {'addon:1:b'});
    });

    test("a track's title read in plain words", () {
      expect(subtitleKind('English SDH'), 'For the hard of hearing');
      expect(subtitleKind('English (CC)'), 'For the hard of hearing');
      expect(subtitleKind('Hearing Impaired'), 'For the hard of hearing');
      expect(subtitleKind('Forced'), 'Only foreign speech');
      expect(subtitleKind('English [Forced]'), 'Only foreign speech');
      expect(subtitleKind('Full'), 'Full');
      expect(subtitleKind('Signs & Songs'), 'Only signs and songs');
      expect(subtitleKind('Hindi'), isNull, reason: 'HI only as a word of its own');
      expect(subtitleKind('Commentary'), isNull);
      expect(subtitleKind(null), isNull);
      expect(subtitleCodecName('subrip'), 'Text, SRT');
      expect(subtitleCodecName('hdmv_pgs_subtitle'), 'Pictures, PGS');
      expect(subtitleLanguageName(null), unknownLanguage);
      expect(subtitleLanguageName('und'), unknownLanguage);
      expect(subtitleLanguageName('fre'), 'French');
      expect(languageInTitle('English SDH'), 'en');
      expect(languageInTitle('Track 3'), isNull);
      expect(languageInTitle('It Follows'), isNull, reason: 'only a language named in full');
    });

    test('grouped by language, the preferred one first, then by name', () {
      final groups = groupSubtitles([_sub('1', 'fre'), _sub('2', 'eng'), _sub('3', 'spa'), _sub('4', 'eng')], wanted: contentLanguage('es'));
      expect(groups.map((g) => g.name), ['Spanish', 'English', 'French']);
      expect(groups[1].subtitles.map((s) => s.id), ['2', '4']);
    });
  });

  group('choosing tracks', () {
    const tracks = [('1', 'eng'), ('2', 'fre')];

    test('audio: the show\'s choice, then the Playback page, else the stream\'s own', () {
      expect(chooseAudio(tracks, global: 'fr'), '2');
      expect(chooseAudio(tracks, show: 'eng', global: 'fr'), '1');
      expect(chooseAudio(tracks, global: languageStream), isNull);
      expect(chooseAudio(tracks, global: 'de'), isNull);
    });

    test('subtitles stay as they are unless set to come on or chosen for the show', () {
      expect(chooseSubtitle(embedded: tracks, addon: const [], addonDone: true, global: 'fr'), isA<SubtitleLeave>());
      expect(chooseSubtitle(embedded: tracks, addon: const [], addonDone: true, show: subtitlesOff, auto: true), isA<SubtitleOff>());
    });

    test('the stream\'s own track in the language first, then an addon\'s', () {
      final own = chooseSubtitle(embedded: tracks, addon: [_sub('x', 'fre')], addonDone: true, global: 'fr', auto: true);
      expect((own as SubtitleTrackPick).id, '2');
      final theirs = chooseSubtitle(embedded: const [('1', 'eng')], addon: [_sub('s', 'spa'), _sub('x', 'fre')], addonDone: false, global: 'fr', auto: true);
      expect((theirs as SubtitleAddonPick).subtitle.id, 'x');
    });

    test('waits for the addons before falling back to the stream\'s first track', () {
      expect(chooseSubtitle(embedded: const [('1', 'eng')], addon: const [], addonDone: false, global: 'fr', auto: true), isA<SubtitleWait>());
      final first = chooseSubtitle(embedded: const [('1', 'eng')], addon: const [], addonDone: true, global: 'fr', auto: true);
      expect((first as SubtitleTrackPick).id, '1');
    });

    test('the show\'s language wins even with subtitles set to stay off', () {
      final c = chooseSubtitle(embedded: tracks, addon: const [], addonDone: true, show: 'fre', global: 'en');
      expect((c as SubtitleTrackPick).id, '2');
    });
  });

  group('asking addons', () {
    late Store store;
    late Directory dir;
    final asked = <String>[];

    setUp(() async {
      asked.clear();
      FlutterSecureStorage.setMockInitialValues({});
      addonHttp = MockClient((r) async {
        final path = Uri.decodeComponent(r.url.path);
        http.Response json(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'});
        if (path.endsWith('/manifest.json')) return json(r.url.host.startsWith('subs') ? subsManifest : fakeStreamManifest);
        asked.add('${r.url.host}$path');
        if (r.url.host.startsWith('subs')) {
          return json({
            'subtitles': [
              {'id': '9', 'url': 'https://dl.example.test/9', 'lang': 'eng'},
            ],
          });
        }
        return json({'streams': []});
      });
      watchStartersOn = false;
      dir = Directory.systemTemp.createTempSync('vws');
      store = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await store.addAddon('https://streams.example.test/k/manifest.json');
      await store.addAddon('https://subs.example.test/manifest.json');
    });
    tearDown(() async {
      addonHttp = null;
      watchStartersOn = true;
      store.dispose();
      dir.deleteSync(recursive: true);
    });

    test('only addons with subtitles are asked, with the file name, and nothing is kept', () async {
      final s = parseStreams({
        'streams': [
          {'name': 'Duck', 'url': 'https://cdn.example.test/a', 'behaviorHints': {'filename': 'Northbound.S01E01.mkv', 'videoSize': 2048}},
        ],
      }, addonId: 1, addonName: 'Test Streams').single;
      final heard = <(int, bool)>[];
      await store.loadSubtitles('series', 'tt9100001:1:1', s, (found, done) => heard.add((found.length, done)));
      expect(asked, ['subs.example.test/subtitles/series/tt9100001:1:1/videoSize=2048&filename=Northbound.S01E01.mkv.json']);
      expect(heard.last, (1, true));
      expect(store.sql('SELECT COUNT(*) AS n FROM addon_cache').first['n'], 0, reason: 'in memory only');
    });

    test('with no subtitle addon it is done at once', () async {
      final id = store.watchAddons().firstWhere((a) => a.manifest.name == 'Test Subs').id;
      store.setAddonOn(id, false);
      final s = parseStreams({
        'streams': [
          {'name': 'Duck', 'url': 'https://cdn.example.test/a'},
        ],
      }, addonId: 1, addonName: 'Test Streams').single;
      final heard = <bool>[];
      await store.loadSubtitles('movie', 'tt9000001', s, (_, done) => heard.add(done));
      expect(heard, [true]);
      expect(asked, isEmpty);
    });
  });
}

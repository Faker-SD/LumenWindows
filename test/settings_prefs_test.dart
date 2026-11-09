import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/brain/scores.dart';
import 'package:vesper/core/data/alert_data.dart' show AlertData;
import 'package:vesper/core/data/capture_data.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/key_data.dart';
import 'package:vesper/core/data/look_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/device.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/core/knobs.dart';
import 'package:vesper/core/sources/xtream_client.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/app_keys.dart';
import 'package:vesper/screens/guide.dart' show anchorOffset;
import 'package:vesper/screens/player_panels.dart' show subtitleLook;
import 'package:vesper/screens/settings_keyboard.dart';
import 'package:vesper/ui/controls.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/scale.dart';

import 'watch_fixtures.dart';

/// Rule 4: a Store asks for scores as it opens, and nothing here may reach out.
class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => throw const SocketException('no network in tests');
}

class _Rec implements CaptureRecorder {
  @override
  bool get dead => false;
  @override
  Future<bool> start(String path) async => true;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> hasData(String path) async => true;
}

Row0Like _game(String id, String state, {String away = '10', String home = '7', int start = 1000}) => {
  'id': id, 'league': 'NBA', 'sport': 'Basketball', 'kind': 'team', 'state': state, 'start_at': start, 'home': 'Los Angeles Lakers', 'away': 'Golden State Warriors', 'home_short': 'LAL', 'away_short': 'GS', 'home_score': home, 'away_score': away,
};

typedef Row0Like = Map<String, Object?>;

void main() {
  late Directory dir;
  late Store s;

  setUpAll(() {
    HttpOverrides.global = _NoNet();
    dir = Directory.systemTemp.createTempSync('vsp');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });
  setUp(() {
    for (final t in ['pref', 'source', 'capture', 'game', 'follow']) {
      s.db.execute('DELETE FROM $t');
    }
    s.changed();
  });
  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    s.dispose();
    HttpOverrides.global = null;
  });

  group('interface size', () {
    test('snaps to steps, and stays between 80 and 150 percent', () {
      expect(snapScale(0.1), closeTo(0.8, 1e-9));
      expect(snapScale(9), closeTo(1.5, 1e-9));
      expect(snapScale(1.12), closeTo(1.1, 1e-9));
      s.setUiScale(1.2);
      s.stepUiScale(1);
      expect(s.uiScale, closeTo(1.25, 1e-9));
    });

    test('a small window holds it back so nothing lays out below the smallest window', () {
      expect(fitScale(1.5, 1000, 704), 1);
      expect(fitScale(1.5, 1500, 1056), closeTo(1.5, 1e-9));
      expect(fitScale(1.5, 1920, 800), closeTo(800 / 704, 1e-9));
      expect(fitScale(0.8, 1000, 704), 0.8);
    });

    testWidgets('lays out on a smaller canvas, paints it up, and presses still land', (t) async {
      t.view.physicalSize = const Size(1600, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var pressed = 0;
      Size? seen;
      await t.pumpWidget(
        MaterialApp(
          builder: (_, child) => UiScale(scale: 1.25, child: child!),
          home: Builder(
            builder: (c) {
              seen = MediaQuery.sizeOf(c);
              return Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.only(left: 1000), child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => pressed++, child: const SizedBox(width: 100, height: 100))));
            },
          ),
        ),
      );
      expect(seen, const Size(1280, 800));
      // Laid out at x 1000 to 1100, so painted at 1250 to 1375.
      await t.tapAt(const Offset(1300, 60));
      await t.pump();
      expect(pressed, 1);
      await t.tapAt(const Offset(1100, 60));
      await t.pump();
      expect(pressed, 1, reason: 'the unscaled place is not the control');
    });

    testWidgets('below 100 percent, the far side of the canvas still answers', (t) async {
      t.view.physicalSize = const Size(1000, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var pressed = 0;
      await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: MediaQuery(data: const MediaQueryData(size: Size(1000, 800)), child: UiScale(scale: 0.8, child: Align(alignment: Alignment.topRight, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => pressed++, child: const SizedBox(width: 50, height: 50)))))));
      await t.tapAt(const Offset(980, 20));
      await t.pump();
      expect(pressed, 1);
    });

    testWidgets('Ctrl and the wheel change the size and the list under it stays put', (t) async {
      final steps = <int>[];
      final list = ScrollController();
      await t.pumpWidget(MaterialApp(home: Stack(fit: StackFit.expand, children: [ListView.builder(controller: list, itemExtent: 50, itemCount: 100, itemBuilder: (_, i) => Text('$i')), Positioned.fill(child: ZoomWheel(onStep: steps.add))])));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendEventToBinding(const PointerScrollEvent(position: Offset(100, 100), scrollDelta: Offset(0, -100)));
      await t.sendEventToBinding(const PointerScrollEvent(position: Offset(100, 100), scrollDelta: Offset(0, 100)));
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(steps, [1, -1]);
      expect(list.offset, 0);
      await t.sendEventToBinding(const PointerScrollEvent(position: Offset(100, 100), scrollDelta: Offset(0, 100)));
      await t.pump();
      expect(steps, hasLength(2), reason: 'without Ctrl the wheel only scrolls');
      expect(list.offset, greaterThan(0));
    });
  });

  group('look', () {
    test('where Vesper opens', () {
      expect(s.startPath(), '/home');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      expect(s.startPath(), '/home');
      s.setPref(openOnPref, 'guide');
      expect(s.startPath(), '/guide');
      s.setPref(openOnPref, 'last');
      s.noteScreen('/sports');
      expect(s.startPath(), '/sports');
      s.noteScreen('/game/42');
      expect(s.startPath(), '/sports', reason: 'one game may be gone by the next launch');
    });

    test('Movies & Shows can be where Vesper opens, and where it left off', () {
      expect(s.openOn, 'last', reason: 'a TV switched off mid-film comes back to it');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      s.noteScreen('/watch/title/series/tt9100001');
      expect(s.startPath(), '/watch/title/series/tt9100001');
      s.noteScreen('/watch/play');
      s.noteScreen('/watch/streams/series/tt9100001');
      expect(s.startPath(), '/watch/title/series/tt9100001', reason: 'the player and stream lists need fresh links, so the title page opens');
      s.noteScreen('/watch/search');
      expect(s.startPath(), '/watch/search');
      s.setPref(openOnPref, 'watch');
      expect(s.startPath(), '/watch');
      expect(openOnChoices['watch'], 'Movies & Shows');
    });

    test('someone with only addons and no TV source can still open Movies & Shows', () {
      s.noteScreen('/watch');
      expect(s.startPath(), '/watch');
      s.setPref(openOnPref, 'guide');
      expect(s.startPath(), '/home');
    });

    test('with addons and no TV source, Vesper opens on Movies & Shows and keeps its place there', () {
      s.db.execute('INSERT INTO addon (addon_key, manifest, pos, enabled, added_at) VALUES (?, ?, 1, 1, 0)', ['k', jsonEncode(fakeManifest)]);
      addTearDown(() => s.db.execute('DELETE FROM addon'));
      expect(s.startPath(), '/watch', reason: 'nothing remembered yet, and Movies & Shows is the one place with anything');
      s.noteScreen('/watch/search');
      s.noteScreen('/home');
      expect(s.startPath(), '/watch/search', reason: 'a stop at the welcome does not wipe the place');
      s.setPref(openOnPref, 'guide');
      expect(s.startPath(), '/home', reason: 'Open on still decides');
      s.setPref(openOnPref, 'last');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      s.noteScreen('/home');
      expect(s.startPath(), '/home', reason: 'with a source, Home is remembered as usual');
    });

    test('with no source, every choice lands on the welcome', () {
      s.setPref(openOnPref, 'guide');
      expect(s.startPath(), '/home');
    });

    test('the clock reads both ways', () {
      final at = DateTime(2026, 1, 2, 15, 5).millisecondsSinceEpoch ~/ 1000;
      addTearDown(() => clockHours24 = false);
      clockHours24 = false;
      expect(clock(at), '3:05 PM');
      clockHours24 = true;
      expect(clock(at), '15:05');
      expect(clock(DateTime(2026, 1, 2, 7, 9).millisecondsSinceEpoch ~/ 1000), '07:09');
    });

    test('density gives rows their room', () {
      expect(Density.named('compact').rows, lessThan(Density.named('standard').rows));
      expect(Density.named('large').rows, greaterThan(1));
      expect(Density.named('nonsense'), Density.standard);
    });

    testWidgets('a theme reaches the window, dialogs and glass, and true black has no glow', (t) async {
      expect(toneFrom('nonsense').name, tones[defaultTone]!.name);
      expect(tones['black']!.bg, const Color(0xFF000000));
      expect(tones['black']!.glow, 0);
      final theme = buildTheme(Colors.blue, tone: tones['harbor']);
      expect(theme.scaffoldBackgroundColor, tones['harbor']!.bg);
      expect(theme.dialogTheme.backgroundColor, tones['harbor']!.solid);
      late Tone seen;
      await t.pumpWidget(MaterialApp(theme: theme, home: Glass0(child: Builder(builder: (c) => Text((seen = c.tone).name)))));
      expect(seen.name, 'Harbor');
      expect(t.widget<ColoredBox>(find.descendant(of: find.byType(Glass0), matching: find.byType(ColoredBox)).first).color, tones['harbor']!.glass);
    });

    test('the side menu hides and reorders, and only within a group', () {
      const nav = [
        ('A', ['/a', '/b', '/c']),
        ('B', ['/d']),
      ];
      List<(String, List<String>)> show(Set<String> hidden, List<String> order) => arrangeNav(nav, (n) => n, hidden: hidden, order: order);
      expect(show(const {}, const []).map((g) => g.$2), [['/a', '/b', '/c'], ['/d']]);
      expect(show(const {'/b'}, const []).first.$2, ['/a', '/c']);
      expect(show(const {}, const ['/c', '/a']).first.$2, ['/c', '/a', '/b']);
      expect(show(const {'/d'}, const []), hasLength(1), reason: 'an empty group goes');
      s.moveMenu(['/a', '/b', '/c'], 2, -1);
      expect(s.menuOrder, ['/a', '/c', '/b']);
      s.setMenuShown('/b', false);
      expect(s.menuHidden, {'/b'});
      s.resetMenu();
      expect(s.menuHidden, isEmpty);
      expect(s.menuOrder, isEmpty);
    });

    test('channel names can stay as the provider sent them', () {
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, number, feed, seen_at) VALUES ('s1:l1', 1, 'live', 'US| News VIP', 'News', 1, 'news', 0)");
      addTearDown(() => s.setPref(cleanNamesPref, '1'));
      expect(s.channel('s1:l1')!['title'], 'News');
      s.setPref(cleanNamesPref, '0');
      expect(s.channel('s1:l1')!['title'], 'US| News VIP');
    });

    test('copies of a channel show as one row, on the best copy', () {
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      void add(String id, String q, int n, String feed) => s.db.execute("INSERT INTO item (id, source_id, kind, name, title, number, feed, quality, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, 0)", [id, '$feed $q', feed, n, feed, q]);
      add('s1:l1', 'SD', 1, 'news');
      add('s1:l2', 'FHD', 2, 'news');
      add('s1:l3', 'HD', 3, 'news');
      add('s1:l4', 'HD', 4, 'film');
      addTearDown(() => s.setPref(groupVariantsPref, '0'));
      expect(s.channelTotal(const ChannelView()), 4);
      s.setPref(groupVariantsPref, '1');
      expect(s.channelTotal(const ChannelView()), 2);
      expect(s.channelPage(const ChannelView(), limit: 10).map((r) => r['id']), ['s1:l2', 's1:l4']);
      expect(s.feeds('s1:l2').map((r) => r['id']), containsAll(['s1:l1', 's1:l3']), reason: 'the others are still there to switch to');
    });

    test('the guide holds now a third of the way in', () {
      expect(anchorOffset(1000, 900, 5000), 700);
      expect(anchorOffset(100, 900, 5000), 0);
      expect(anchorOffset(5900, 900, 5000), 5000);
    });
  });

  group('playback', () {
    const on = PlayerPrefs();
    test('the next episode follows both switches', () {
      NextStep at(PlayerPrefs prefs, int left, {bool ended = false, bool cancelled = false}) => nextStep(prefs: prefs, leftS: left, ended: ended, leadS: 20, cancelled: cancelled);
      expect(at(on, 100), NextStep.nothing);
      expect(at(on, 15), NextStep.showCard);
      expect(at(on, 0), NextStep.playNext);
      expect(at(on, 15, cancelled: true), NextStep.nothing);
      expect(at(on, 0, cancelled: true), NextStep.nothing);
      expect(at(const PlayerPrefs(autoNext: false), 15), NextStep.showCard);
      expect(at(const PlayerPrefs(autoNext: false), 0), NextStep.nothing, reason: 'it waits to be chosen');
      expect(at(const PlayerPrefs(nextButton: false), 15), NextStep.nothing);
      expect(at(const PlayerPrefs(nextButton: false), 0, ended: true), NextStep.playNext);
    });

    test('a player opens at the volume left last, unless that is turned off', () {
      expect(s.keepVolume, isTrue, reason: 'on at first');
      expect(s.openingVolume, 100, reason: 'nothing left yet');
      s.setPref(volumePref, '50.0');
      expect(s.openingVolume, 50);
      s.setPref(rememberVolumePref, '0');
      expect(s.openingVolume, 100);
    });

    test('channel switching waits only when asked, and always a little on a remote', () {
      expect(zapWait(on, tv: false), isNull);
      expect(zapWait(on, tv: true), const Duration(milliseconds: 280));
      expect(zapWait(const PlayerPrefs(zapDelayMs: 500), tv: false), const Duration(milliseconds: 500));
      expect(zapWait(const PlayerPrefs(zapDelayMs: 500), tv: true), const Duration(milliseconds: 780));
    });

    test('the controls hide on time, or never', () {
      expect(on.hideAfter, const Duration(milliseconds: 1500), reason: 'Live clears the picture quickly');
      expect(const PlayerPrefs(hideAfterS: 8).hideAfter, const Duration(seconds: 8));
      expect(const PlayerPrefs(hideAfterS: 0).hideAfter, isNull);
      tvMode = true;
      addTearDown(() => tvMode = null);
      expect(on.hideAfter, const Duration(milliseconds: 4600));
    });

    test('one stall is a hiccup, and two close together is a stream that keeps freezing', () {
      final w = FreezeWatch();
      final t0 = DateTime(2026);
      expect(w.note(t0), isFalse);
      expect(w.note(t0.add(const Duration(minutes: 7))), isFalse, reason: 'too far apart');
      expect(w.note(t0.add(const Duration(minutes: 8))), isTrue);
      w.reset();
      expect(w.note(t0.add(const Duration(minutes: 9))), isFalse);
    });

    test('quality steps down one at a time', () {
      const v = [HlsVariant('a', 9, 1080, null, true), HlsVariant('b', 5, 720, null, true), HlsVariant('c', 2, 480, null, true)];
      expect(lowerHeight(v, null), 720);
      expect(lowerHeight(v, 720), 480);
      expect(lowerHeight(v, 480), isNull);
      expect(lowerHeight(v.sublist(0, 1), null), isNull);
    });

    test('each setting becomes the right libmpv property', () {
      expect(on.engineProps(live: true)['cache'], 'auto');
      expect((on.engineProps(live: true)['cache-pause-initial'], on.engineProps(live: true)['cache-pause-wait']), ('yes', '$liveCushionS'));
      expect((on.engineProps(live: false)['cache-pause-initial'], on.engineProps(live: false)['cache-pause-wait']), ('no', '1'));
      expect(on.engineProps(live: true)['stream-lavf-o'], contains('reconnect_streamed=1'));
      final buffered = const PlayerPrefs(bufferSeconds: 15).engineProps(live: true);
      expect((buffered['cache'], buffered['cache-secs'], buffered['cache-pause-wait'], buffered['cache-pause-initial']), ('yes', '15', '15', 'yes'));
      expect(const PlayerPrefs(deinterlace: true).engineProps(live: true)['deinterlace'], 'yes');
      expect(const PlayerPrefs(audioDelayMs: -250).engineProps(live: true)['audio-delay'], '-0.25');
      final boost = const PlayerPrefs(boostDb: 6).engineProps(live: false);
      expect((boost['replaygain'], boost['replaygain-fallback']), ('track', '6'));
      expect(on.engineProps(live: false)['replaygain'], 'no');
      expect(const PlayerPrefs(threads: 2).engineProps(live: true)['vd-lavc-threads'], '2');
    });

    test('passthrough follows the kind of stream', () {
      const films = PlayerPrefs(spdifFilms: true);
      expect(films.engineProps(live: false)['audio-spdif'], contains('dts'));
      expect(films.engineProps(live: true)['audio-spdif'], '');
      expect(const PlayerPrefs(spdifLive: true).engineProps(live: true)['audio-spdif'], contains('ac3'));
    });

    test('tracks are chosen by language, and Stream default leaves them alone', () {
      const tracks = [('no', null), ('auto', null), ('1', 'eng'), ('2', 'SPA')];
      expect(audioTrackToPick(tracks, 'es'), '2');
      expect(audioTrackToPick(tracks, languageStream), isNull);
      expect(audioTrackToPick(tracks, 'de'), isNull);
      expect(wantedLanguage('auto', locale: 'fr_CA')!.code, 'fr');
      expect(subtitleToPick(tracks, 'es', auto: false), isNull, reason: 'off stays off');
      expect(subtitleToPick(tracks, 'es', auto: true), '2');
      expect(subtitleToPick(tracks, 'de', auto: true), '1', reason: 'its first track rather than nothing');
    });

    test('the page reads back, and Reset puts it all back', () {
      s.setPref(autoNextPref, '0');
      s.setPref(bufferSecondsPref, '8');
      s.setPref(hideAfterPref, '0');
      s.setPref(boostPref, '9');
      s.setPref('audio.s1:l1', 'en|Main');
      final r = s.playerPrefs;
      expect((r.autoNext, r.bufferSeconds, r.hideAfter, r.boostDb), (false, 8, null, 9));
      s.resetPlayback();
      final b = s.playerPrefs;
      expect((b.autoNext, b.bufferSeconds, b.boostDb), (true, 0, 0));
      expect(s.pref('audio.s1:l1'), 'en|Main', reason: 'a track kept for a channel is not on that page');
    });

    test('subtitles take their look from the settings', () {
      expect(subtitleLook(s).style.color, subtitleColors['White']);
      expect(subtitleLook(s).style.backgroundColor, isNull);
      s.setPref(subtitleColorPref, 'Yellow');
      s.setPref(subtitleSizePref, '48');
      s.setPref(subtitleBackPref, 'solid');
      s.setPref(subtitlePositionPref, '80');
      final c = subtitleLook(s);
      // A solid box saved before box darkness was its own setting reads as the darkest box.
      expect((c.style.color, c.style.fontSize, c.style.backgroundColor), (subtitleColors['Yellow'], 48.0, subtitleBox.withValues(alpha: 0.75)));
      expect(c.padding.bottom, 24 + 20 * 8);
    });
  });

  group('recording', () {
    test('start early and end late move the real scheduler', () async {
      var now = 900;
      final sch = CaptureScheduler(s, recorder: (_) => _Rec(), clock: () => now);
      s.setPref(startEarlyPref, '60');
      s.setPref(endLatePref, '300');
      final id = scheduleCapture(s, 's1:la', 'Show', 1000, 2000);
      await sch.tick();
      expect(sch.running, 0, reason: 'still 100 seconds early, and only 60 was asked for');
      now = 940;
      await sch.tick();
      expect(sch.running, 1);
      now = 2200;
      await sch.tick();
      expect(sch.running, 1, reason: 'the end is still 100 seconds off');
      now = 2300;
      await sch.tick();
      expect(sch.running, 0);
      expect(s.sql('SELECT state FROM capture WHERE id = ?', [id]).single['state'], 'done');
      await sch.stop();
    });

    test('the settings apply to what is already scheduled, and a set padding stays', () {
      final follows = s.sql('SELECT * FROM capture WHERE id = ?', [scheduleCapture(s, 's1:la', 'A', 1000, 2000)]).single;
      final fixed = s.sql('SELECT * FROM capture WHERE id = ?', [scheduleCapture(s, 's1:la', 'B', 3000, 4000, padS: 30)]).single;
      expect(captureOpensAt(follows, (early: 300, late: 0)), 700);
      expect(captureClosesAt(follows, (early: 0, late: 60)), 2060);
      expect(captureOpensAt(fixed, (early: 300, late: 0)), 2970);
    });

    test('the folder moves where new recordings go, and a bad one is refused', () async {
      final to = p.join(dir.path, 'elsewhere');
      expect(await s.setRecordingsDir(to), isTrue);
      expect(s.recordingsDir, to);
      expect(p.dirname(await s.capturePath('Show', 1)), to);
      final file = File(p.join(dir.path, 'a-file'))..writeAsStringSync('x');
      expect(await s.setRecordingsDir(p.join(file.path, 'inside')), isFalse);
      expect(s.recordingsDir, to);
      await s.setRecordingsDir(null);
      expect(s.recordingsDir, s.recordingsHome);
    });
  });

  group('sports', () {
    Row0Like? stored(String id) => s.game(id);

    test('Delay scores holds a score back, then lets it through', () {
      s.setPref(scoreDelayPref, '60');
      s.storeGames([_game('NBA:1', 'in', away: '10')]);
      expect(stored('NBA:1'), isNull);
      final t = nowS();
      s.releaseScores(t + 30);
      expect(stored('NBA:1'), isNull);
      s.releaseScores(t + 61);
      expect(stored('NBA:1')!['away_score'], '10');
    });

    test('readings land in order, and a game that has not started never waits', () {
      s.setPref(scoreDelayPref, '60');
      s.storeGames([_game('NBA:9', 'pre')]);
      expect(stored('NBA:9'), isNotNull);
      s.storeGames([_game('NBA:9', 'in', away: '2')]);
      s.storeGames([_game('NBA:9', 'in', away: '4')]);
      expect(stored('NBA:9')!['state'], 'pre');
      s.releaseScores(nowS() + 61);
      expect(stored('NBA:9')!['away_score'], '4');
    });

    test('alerts wait with the score', () {
      s.setAlertsOn(true);
      s.db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 1)");
      s.storeGames([_game('NBA:5', 'in', away: '10')]);
      s.storeGames([_game('NBA:5', 'in', away: '12')]);
      s.alertBook.shown.clear();
      s.setPref(scoreDelayPref, '60');
      s.storeGames([_game('NBA:5', 'in', away: '15')]);
      expect(s.alertBook.shown, isEmpty);
      s.releaseScores(nowS() + 61);
      expect(s.alertBook.shown, hasLength(1));
      s.alertBook.shown.clear();
    });

    test('turning the delay off lets go of what was held', () {
      s.setPref(scoreDelayPref, '300');
      s.storeGames([_game('NBA:3', 'in')]);
      s.setPref(scoreDelayPref, '0');
      s.releaseScores();
      expect(stored('NBA:3'), isNotNull);
    });

    test('live scores refresh on the chosen interval', () async {
      var runs = 0;
      s.liveRefresh = () async => runs++;
      addTearDown(() => s.liveRefresh = null);
      s.setPref(liveEveryPref, '15');
      final t = nowS() + 1000;
      s.liveScoreTick(t);
      expect(runs, 1);
      s.liveScoreTick(t + 10);
      expect(runs, 1);
      s.liveScoreTick(t + 15);
      expect(runs, 2);
      s.setPref(liveEveryPref, '1800');
      s.liveScoreTick(t + 60);
      expect(runs, 2);
      s.liveScoreTick(t + 15 + 1800);
      expect(runs, 3);
    });

    test('a game previews its best feed by itself unless turned off, when on or soon', () {
      final now = nowS();
      final sure = Feed('a', 'A', null, null, Score.sure, 'why');
      final guess = Feed('b', 'B', null, null, Score.likely, 'why');
      final live = _game('1', 'in');
      final later = _game('2', 'pre', start: now + 3600);
      final soon = _game('3', 'pre', start: now + 600);
      expect(s.previewsGame(live, sure, now), isTrue, reason: 'on unless turned off');
      expect(s.previewsGame(soon, sure, now), isTrue);
      expect(s.previewsGame(later, sure, now), isFalse);
      expect(s.previewsGame(live, guess, now), isTrue, reason: 'the best feed plays whatever its certainty');
      expect(s.previewsGame(live, null, now), isFalse);
      s.setPref(autoPreviewPref, '0');
      expect(s.previewsGame(live, sure, now), isFalse);
    });

    test('feed language and home area rank feeds without changing how sure they are', () {
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      void add(String id, String title) => s.db.execute("INSERT INTO item (id, source_id, kind, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, 'espn', 0)", [id, title, title]);
      add('s1:l1', 'ES: ESPN');
      add('s1:l2', 'US: ESPN');
      add('s1:l3', 'ESPN Boston');
      final g = {'home': 'A B', 'away': 'C D', 'networks': 'ESPN', 'sport': 'Basketball', 'start_at': 1000, 'kind': 'team', 'league': 'NBA'};
      List<Object?> ids() => s.scout.feeds(g).map((f) => f.id).toList();
      s.setPref(feedLanguagePref, 'es');
      expect(ids().first, 's1:l1');
      s.setPref(feedLanguagePref, 'en');
      expect(ids().first, 's1:l2');
      s.setPref(homeAreaPref, 'boston');
      s.setPref(feedLanguagePref, 'stream');
      final feeds = s.scout.feeds(g);
      expect(feeds.first.id, 's1:l3');
      expect(feeds.first.score, feeds.last.score, reason: 'ranking is not certainty');
    });

    test('a language tag is read from the front of a name', () {
      final es = contentLanguage('es')!;
      expect(feedInLanguage('ES: Fútbol', es), isTrue);
      expect(feedInLanguage('[LATAM] Deportes', es), isTrue);
      expect(feedInLanguage('US| ESPN', es), isFalse);
      expect(feedInLanguage('ESPN Spanish', es), isTrue);
      expect(feedIsLocal('NBC Boston HD', localWords('Boston')), isTrue);
      expect(feedIsLocal('NBC Bostonian', localWords('Boston')), isFalse);
      expect(feedIsLocal('NBC', localWords('')), isFalse);
    });
  });

  group('keys', () {
    test('a changed key survives saving, and the rest keep theirs', () {
      final m = KeyMap().withKey(Cmd.mute, const Bind(LogicalKeyboardKey.keyU, ctrl: true)).withKey(Cmd.record, null);
      final back = KeyMap.read(m.write());
      expect(back.of(Cmd.mute).single.label, 'Ctrl U');
      expect(back.of(Cmd.record), isEmpty);
      expect(back.of(Cmd.stats).single.key, LogicalKeyboardKey.keyI);
      expect(KeyMap.read('not json').isDefault, isTrue);
    });

    test('a key in use is named, and a different place can share it', () {
      final m = KeyMap();
      expect(m.holder(Cmd.mute, const Bind(LogicalKeyboardKey.keyF)), Cmd.fullscreen, reason: 'Anywhere reaches the player too');
      expect(m.holder(Cmd.layout, const Bind(LogicalKeyboardKey.keyL)), isNull, reason: 'Multi and the player never meet');
      expect(m.holder(Cmd.mute, const Bind(LogicalKeyboardKey.keyL)), Cmd.toLive);
      expect(m.holder(Cmd.mute, const Bind(LogicalKeyboardKey.keyM)), isNull, reason: 'its own key');
      expect(m.holder(Cmd.mute, const Bind(LogicalKeyboardKey.keyL, ctrl: true)), isNull);
    });

    test('a remapped key does the command and the old key stops', () {
      final m = KeyMap().withKey(Cmd.search, const Bind(LogicalKeyboardKey.keyY, ctrl: true));
      expect(m.hit(KeyScope.anywhere, const Bind(LogicalKeyboardKey.keyY, ctrl: true)), Cmd.search);
      expect(m.hit(KeyScope.anywhere, const Bind(LogicalKeyboardKey.keyK, ctrl: true)), isNull);
    });

    testWidgets('the player answers the new key and not the old one', (t) async {
      var muted = 0;
      Widget box(KeyMap m) => CallbackShortcuts(bindings: keyBindings(m, {Cmd.mute: () => muted++}), child: const Focus(autofocus: true, child: SizedBox()));
      await t.pumpWidget(MaterialApp(home: box(KeyMap())));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.keyM);
      expect(muted, 1);
      await t.pumpWidget(MaterialApp(home: box(KeyMap().withKey(Cmd.mute, const Bind(LogicalKeyboardKey.keyU)))));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.keyM);
      expect(muted, 1);
      await t.sendKeyEvent(LogicalKeyboardKey.keyU);
      expect(muted, 2);
    });

    test('plain keys leave a text box alone, and Ctrl ones still work', () {
      final m = KeyMap();
      const slash = Bind(LogicalKeyboardKey.slash);
      const ctrlK = Bind(LogicalKeyboardKey.keyK, ctrl: true);
      expect(AppKeys.commandFor(m, slash, typing: false), Cmd.search);
      expect(AppKeys.commandFor(m, slash, typing: true), isNull);
      expect(AppKeys.commandFor(m, ctrlK, typing: true), Cmd.search);
      expect(AppKeys.commandFor(m, const Bind(LogicalKeyboardKey.f1), typing: false), Cmd.shortcuts);
      expect(AppKeys.commandFor(m, const Bind(LogicalKeyboardKey.question, shift: true), typing: false), Cmd.shortcuts);
      expect(AppKeys.commandFor(m, const Bind(LogicalKeyboardKey.digit4, ctrl: true), typing: false), Cmd.sports);
      expect(AppKeys.commandFor(m, const Bind(LogicalKeyboardKey.comma, ctrl: true), typing: false), Cmd.settings);
    });

    test('interface size keys and Ctrl 0 change the size through the global handler', () {
      final keys = AppKeys(store: s, go: (_) {}, back: () {}, sheet: () => null);
      s.setUiScale(1);
      keys.run(Cmd.sizeUp);
      expect(s.uiScale, closeTo(1.05, 1e-9));
      keys.run(Cmd.sizeDown);
      keys.run(Cmd.sizeDown);
      expect(s.uiScale, closeTo(0.95, 1e-9));
      keys.run(Cmd.sizeReset);
      expect(s.uiScale, 1);
    });

    test('screen keys go to the screen', () {
      final went = <String>[];
      final keys = AppKeys(store: s, go: went.add, back: () {}, sheet: () => null);
      keys.run(Cmd.guide);
      keys.run(Cmd.settings);
      keys.run(Cmd.search);
      expect(went, ['/guide', '/settings', '/search']);
    });

    test('Back walks the trail on a desktop whose screens replace each other', () {
      final b = BackTrail();
      for (final x in ['/home', '/live', '/guide']) {
        b.visit(x);
      }
      expect(b.back(), '/live');
      b.visit('/live');
      expect(b.back(), '/home');
      b.visit('/home');
      expect(b.back(), isNull);
    });

    test('every command is in the help list, in the same words, with its real keys', () {
      final inList = {for (final (_, rows) in shortcutGroups) ...rows.where((k) => k.cmd != null)};
      expect(inList.map((k) => k.cmd).toSet(), Cmd.values.toSet());
      for (final k in inList) {
        final c = k.cmd!;
        expect(k.does, c.does, reason: c.name);
        expect(k.keys, c.keys.isEmpty ? 'No key' : KeyMap().labels(c).join(', '), reason: c.name);
      }
    });

    testWidgets('pressing a taken key says so and changes nothing, and a free key is saved', (t) async {
      s.resetKeys();
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.blue), home: Builder(builder: (c) => TextButton(onPressed: () => showDialog<void>(context: c, builder: (_) => const KeyCatch(Cmd.mute)), child: const Text('go'))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.pump();
      expect(find.textContaining('F is already Full screen'), findsOneWidget);
      expect(s.keys.isDefault, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.keyU);
      await t.pumpAndSettle();
      expect(s.keys.of(Cmd.mute).single.key, LogicalKeyboardKey.keyU);
      expect(find.byType(KeyCatch), findsNothing);
    });
  });

  group('user agent', () {
    tearDown(() => netAgent = null);

    test('sign-ins use it, and go back to the usual name without it', () async {
      final sent = <String?>[];
      http.Client mock() => MockClient((r) async {
        sent.add(r.headers['User-Agent']);
        return http.Response('{"user_info":{"auth":1}}', 200);
      });
      await XtreamClient(base: 'http://fixture.test', user: 'u', password: 'p', client: mock()).login();
      s.setPref(netAgentPref, 'MyPlayer/1');
      expect(netAgent, 'MyPlayer/1');
      await XtreamClient(base: 'http://fixture.test', user: 'u', password: 'p', client: mock()).login();
      s.setPref(netAgentPref, '  ');
      expect(netAgent, isNull);
      expect(sent, ['VLC/3.0.20', 'MyPlayer/1']);
    });

    test('list checks and playback use it', () async {
      String? seen;
      s.setPref(netAgentPref, 'MyPlayer/1');
      await checkPlaylist('http://fixture.test/a.m3u', client: MockClient((r) async {
        seen = r.headers['User-Agent'];
        return http.Response('#EXTM3U', 200);
      }));
      expect(seen, 'MyPlayer/1');
      expect(engineAgent, 'MyPlayer/1');
      s.setPref(netAgentPref, '');
      expect(engineAgent, 'libmpv');
    });

    test('the import isolate sends it for a playlist and its guide', () async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final seen = <String, String?>{};
      final base = 'http://127.0.0.1:${server.port}';
      server.listen((r) {
        seen[r.uri.path] = r.headers.value('user-agent');
        r.response.write(r.uri.path == '/a.m3u' ? '#EXTM3U url-tvg="$base/g.xml"\n#EXTINF:-1,One\n$base/1.ts\n' : '<tv></tv>');
        r.response.close();
      });
      s.db.execute("INSERT INTO source (id, name, type, url) VALUES (7, 'A', 'm3u', ?)", ['$base/a.m3u']);
      await runImport(ImportJob(dbPath: s.dbPath, sourceId: 7, type: 'm3u', url: '$base/a.m3u', agent: 'MyPlayer/1')).drain<void>();
      expect(seen['/a.m3u'], 'MyPlayer/1');
      expect(seen['/g.xml'], 'MyPlayer/1');
    });
  });
}

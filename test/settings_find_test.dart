import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/addon_player_settings.dart';
import 'package:vesper/screens/settings_playback.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/ui/found_row.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/subtitle_beside.dart';

import 'quiet_store.dart';

// The owner, 2026-12-25: Settings' search finds the closest thing, in Spanish too, and goes to it; and a subtitle
// sample stays in sight while its settings change.

void main() {
  test('a slip, another word or Spanish finds the nearest setting', () {
    for (final (q, section, label) in const [
      ('subtitulos amarillos', 'Playback', 'Subtitle color'),
      ('tamaño subtitulos', 'Playback', 'Subtitle size'),
      ('subtitel size', 'Playback', 'Subtitle size'),
      ('actualizaciones', 'Startup and updates', 'Updates'),
      ('descargas', 'Downloads', 'Download folder'),
      ('grabaciones', 'Recording', 'Recordings folder'),
      ('atajos', 'Keyboard and input', 'Shortcuts'),
      ('marcadores', 'Sports', 'Hide scores'),
    ]) {
      final hits = settingsHits(q);
      expect(hits.keys.firstOrNull, section, reason: '$q → $hits');
      expect(hits[section], contains(label), reason: '$q → $hits');
    }
    expect(settingsHits('zzzz'), isEmpty);
  });

  group('with a store', () {
    late Directory d;
    late Store s;
    setUp(() {
      d = Directory.systemTemp.createTempSync('find');
      s = quietStore(p.join(d.path, 'v.db'), d.path);
    });
    tearDown(() {
      s.dispose();
      d.deleteSync(recursive: true);
    });

    Widget app(Widget w) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: w)));

    for (final (width, right) in const [(1240.0, true), (620.0, false)]) {
      testWidgets('the sample stays put and follows a change, $width wide', (t) async {
        t.view.physicalSize = Size(width, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(app(SubtitleBeside(child: ListView(children: const [PlaybackSection()]))));
        final was = t.getRect(find.byType(SubtitleSample));
        expect(was.left > width / 2, right);
        expect(was.top, lessThan(80));
        await t.drag(find.byType(ListView), const Offset(0, -600));
        await t.pump();
        expect(t.getRect(find.byType(SubtitleSample)), was);
        s.setPref(subtitleColorPref, 'Yellow');
        await t.pump();
        final line = t.widget<Text>(find.descendant(of: find.byType(SubtitleSample), matching: find.byType(Text)));
        expect(line.style!.color, subtitleColors['Yellow']);
      });
    }

    testWidgets('a result opens its page at the setting, lit', (t) async {
      t.view.physicalSize = const Size(900, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(FoundRow(label: 'Subtitle position', child: ListView(children: const [PlaybackSection()]))));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 40));
      }
      expect(t.getRect(find.text('Subtitle position')).top, inInclusiveRange(0, 650));
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('the player\'s settings hold the sample over the subtitle lines', (t) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(AddonPlayerSettings(onClose: () {})));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await t.pumpAndSettle();
      expect(find.text('Outline color'), findsOneWidget);
      expect(t.getRect(find.byType(SubtitleSample)).top, lessThan(170));
      expect(t.takeException(), isNull);
    });
  });
}

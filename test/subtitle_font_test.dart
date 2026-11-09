import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_filler.dart' show isAnime;
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/data/subtitle_data.dart';
import 'package:vesper/core/popout_open.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/settings_playback.dart';
import 'package:vesper/screens/watch/watch_subtitle_style.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/subtitle_look.dart';

import 'quiet_store.dart';

// Subtitle fonts: Easy to read by default, a pick of five, and anime in its own
// font unless that is turned off. The titles are made up.

Meta _meta(Map<String, Object?> m) => parseMeta({
  'meta': {'id': 'tt9000002', 'type': 'series', 'name': 'Paper Lanterns', ...m},
})!;

void main() {
  late Store s;
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vsf');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('Easy to read is the default, and a saved pick reads back', () {
    expect(s.subtitleStyle.font, SubtitleFont.easy);
    expect(s.subtitleStyle.animeFont, isTrue);
    s.setPref(subtitleFontPref, 'classic');
    expect(s.subtitleStyle.font, SubtitleFont.classic);
    s.setPref(subtitleFontPref, 'gone');
    expect(s.subtitleStyle.font, SubtitleFont.easy, reason: 'an unknown name falls back to the default');
  });

  test('anime draws in the Anime font unless that is off, and Reset puts both back', () {
    s.setPref(subtitleFontPref, 'clean');
    expect(subtitleLook(s).style.fontFamily, 'VesperSubClean');
    expect(subtitleLook(s, anime: true).style.fontFamily, 'Trebuchet MS');
    s.setPref(subtitleAnimeFontPref, '0');
    expect(subtitleLook(s, anime: true).style.fontFamily, 'VesperSubClean', reason: 'the pick, for anime too');
    s.resetSubtitleStyle();
    expect((s.pref(subtitleFontPref), s.pref(subtitleAnimeFontPref)), (null, null));
    expect(playbackPrefs, containsAll([subtitleFontPref, subtitleAnimeFontPref]), reason: 'the Playback page Reset too');
  });

  test('each font has a face, with its own weight', () {
    for (final f in SubtitleFont.values) {
      expect(subtitleFaces[f], isNotNull, reason: f.label);
    }
    expect(subtitleFace(SubtitleFont.classic).fontWeight, FontWeight.w800);
    expect(subtitleFace(SubtitleFont.standard).fontFamily, uiFont);
  });

  test('what counts as anime', () {
    expect(isAnime(_meta({'id': 'kitsu:1', 'genres': <String>[]})), isTrue, reason: 'an anime addon id');
    expect(isAnime(_meta({'genres': ['Anime']})), isTrue);
    expect(isAnime(_meta({'genres': ['Animation'], 'country': 'Japan'})), isTrue);
    expect(isAnime(_meta({'genres': ['Animation'], 'language': 'ja'})), isTrue);
    expect(isAnime(_meta({'genres': ['Animation'], 'country': 'United States'})), isFalse, reason: 'a cartoon from elsewhere');
    expect(isAnime(_meta({'genres': ['Animation'], 'country': 'Jamaica'})), isFalse);
    expect(isAnime(_meta({'genres': ['Drama'], 'country': 'Japan'})), isFalse, reason: 'live action');
    const preview = MetaPreview(id: 'tt9000003', type: 'series', name: 'Paper Lanterns', genres: ['Animation']);
    expect(isAnime(preview), isFalse, reason: 'without the full details, Animation alone is not enough');
  });

  test('the pop-out window gets the font', () {
    const st = SubtitleStyle(font: SubtitleFont.anime, animeFont: false);
    final back = PopOpen.fromMsg(const PopOpen(url: 'https://cdn.example.test/x', title: 'X', subStyle: st).toMsg())!.subStyle;
    expect((back.font, back.animeFont), (SubtitleFont.anime, false));
    final old = PopOpen.fromMsg(const PopOpen(url: 'https://cdn.example.test/x', title: 'X').toMsg())!.subStyle;
    expect((old.font, old.animeFont), (SubtitleFont.easy, true));
  });

  testWidgets('on anime, the Style tab says the Anime font stands in', (t) async {
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SubtitleStylePane(anime: true)))));
    await t.pump();
    expect(find.textContaining('This is anime'), findsOneWidget);
    await t.tap(find.text('Off').first);
    await t.pump();
    expect(s.pref(subtitleAnimeFontPref), '0');
    expect(find.textContaining('This is anime'), findsNothing);
  });

  testWidgets('Settings, Playback has the font and the anime switch', (t) async {
    t.view.physicalSize = const Size(1600, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SingleChildScrollView(child: PlaybackSection())))));
    await t.pump();
    expect(find.text('Subtitle font'), findsOneWidget);
    expect(find.text('Anime uses its own font'), findsOneWidget);
    await t.tap(find.text('Classic'));
    await t.pump();
    expect(s.subtitleStyle.font, SubtitleFont.classic);
  });
}

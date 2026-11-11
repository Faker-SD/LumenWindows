import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stream_trim.dart';
import 'package:vesper/core/addons/streams.dart' show parseStreams;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart' show clearStreamCache;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/addon_play_overlay.dart' show isDolbyVisionOnly;
import 'package:vesper/screens/channel_dialogs.dart' show tellUndo;
import 'package:vesper/screens/watch/watch_clip_window.dart';
import 'package:vesper/screens/watch/watch_preview.dart' show watchPreviews;
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', background: 'https://image.example.test/t/p/original/go-bg.jpg');

void main() {
  setUp(() {
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      // No streams at all for the film.
      if (path.contains('/stream/')) return _json({'streams': <Object>[]});
      return _json({'metas': <Object>[]});
    });
  });
  tearDown(() {
    addonHttp = null;
    watchPreviews.reset();
  });

  testWidgets('the Trailer window says so when no copy is ready, instead of a still picture', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vclip');
    final store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      return s;
    }))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
    });
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(accentFrom(null)),
          home: Scaffold(body: WatchClipWindow(_film, onClose: () {})),
        ),
      ),
    );
    expect(find.text('Finding a copy of the film…'), findsOneWidget);
    for (var i = 0; i < 20 && find.textContaining('No copy is ready').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.textContaining('No copy is ready to play right now'), findsOneWidget);
  });

  test('a Dolby Vision-only picture is known by its color matrix or by profile 5', () {
    expect(isDolbyVisionOnly(matrix: 'dolbyvision'), isTrue);
    expect(
      isDolbyVisionOnly(matrix: 'bt.2020-ncl', profile: '5'),
      isTrue,
      reason: 'the graphics card can hide the matrix',
    );
    expect(
      isDolbyVisionOnly(matrix: 'bt.2020-ncl', profile: '8'),
      isFalse,
      reason: 'profile 8 has an HDR10 picture underneath',
    );
    expect(isDolbyVisionOnly(matrix: 'bt.709'), isFalse);
  });

  test('Leave out Dolby Vision also reads the file name', () {
    final all = parseStreams(
      {
        'streams': [
          {
            'name': 'Addon 4K',
            'title': 'Spider-Man 2160p WEB',
            'url': 'https://x.example.test/1',
            'behaviorHints': {'filename': 'Spider.Man.2026.2160p.iT.WEB-DL.DV.HEVC.mkv'},
          },
          {
            'name': 'Addon 4K',
            'title': 'Spider-Man 2160p WEB',
            'url': 'https://x.example.test/2',
            'behaviorHints': {'filename': 'Spider.Man.2026.2160p.WEB-DL.HDR10.HEVC.mkv'},
          },
        ],
      },
      addonId: 1,
      addonName: 'Addon',
    );
    final kept = const StreamTrim(noDv: true).cut(all);
    expect([for (final s in kept) s.url], ['https://x.example.test/2']);
  });

  testWidgets('the Removed note with Undo goes away by itself after 3 s', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => tellUndo(c, 'Removed TNT Sports 1', undo: () {}),
              child: const Text('remove'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('remove'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Removed TNT Sports 1'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('Removed TNT Sports 1'), findsNothing);
  });
}

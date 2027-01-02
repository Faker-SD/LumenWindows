import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/brain/sagas.dart';
import 'package:vesper/core/data/saga_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_sagas.dart';
import 'package:vesper/screens/watch/watch_sagas_all.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// The sagas: the row, a saga's page, and marking a title seen by hand.

final _all = readSagas(jsonDecode(File('assets/sagas/sagas.json').readAsStringSync()));

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (path.endsWith('/meta/series/tt0903747.json')) {
        return _json({
          'meta': {
            'id': 'tt0903747',
            'type': 'series',
            'name': 'Breaking Bad',
            'releaseInfo': '2008-2013',
            'videos': [
              for (final s in const [1, 2])
                for (final e in const [1, 2]) {'id': 'tt0903747:$s:$e', 'season': s, 'episode': e, 'title': 'x', 'released': '2008-0$s-0${e}T00:00:00.000Z'},
            ],
          },
        });
      }
      // a number that is another title
      if (path.endsWith('/meta/movie/tt9243946.json')) {
        return _json({
          'meta': {'id': 'tt9243946', 'type': 'movie', 'name': 'Cooking at home', 'releaseInfo': '1971'},
        });
      }
      return _json({'metas': <Object>[]});
    });
    WatchSagas.i.show(_all);
  });
  tearDown(() => addonHttp = null);

  Future<Store> boot(WidgetTester t, Widget page, {Size size = const Size(1440, 900), void Function(Store s)? before}) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vsaga');
    final store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      before?.call(s);
      return s;
    }))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
    });
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: page))));
    await settle(t);
    return store;
  }

  test('the same rules and the same list everywhere', () {
    expect(_all.length, greaterThan(20));
    for (final s in _all) {
      for (final r in s.routes) {
        expect({for (final t in r.titles) t.key}, {for (final t in s.titles) t.key}, reason: s.id);
      }
    }
  });

  testWidgets('a saga says the next one, by season, and leaves out a number that is another title', (t) async {
    final s = await boot(t, const WatchSagaPage(id: 'breaking-bad'));
    expect(find.text('0 of 11 watched'), findsOneWidget, reason: 'twelve, less the one that is another title');
    expect(find.text('Start · Breaking Bad S1'), findsOneWidget);
    final one = WatchSagas.i.of('breaking-bad')!.titles.first;
    s.markSaga(one, true);
    await settle(t);
    expect(s.watchedVideos('series', 'tt0903747'), {'tt0903747:1:1', 'tt0903747:1:2'});
    expect(find.text('Continue · Breaking Bad S2'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('saga route 1')));
    await settle(t);
    expect(find.text('Continue · Better Call Saul S1'), findsOneWidget, reason: 'the story starts there');
    s.markSaga(one, false);
    await settle(t);
    expect(find.text('0 of 11 watched'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('all of them by kind, and found by a title of theirs', (t) async {
    await boot(t, const WatchAllSagas(), before: (s) => s.markSaga(WatchSagas.i.of('rocky')!.titles.first, true));
    expect(find.byType(WatchSagaCard), findsOneWidget, reason: 'opens on what is begun');
    await t.tap(find.byKey(const ValueKey('sagas Horror')));
    await settle(t);
    expect(find.byKey(const ValueKey('saga halloween')), findsOneWidget);
    await t.enterText(find.byType(TextField), 'skyfall');
    await settle(t);
    expect(find.byKey(const ValueKey('saga james-bond')), findsOneWidget);
    expect(find.byType(WatchSagaCard), findsOneWidget);
    for (final size in const [Size(520, 800), Size(3440, 1000)]) {
      t.view.physicalSize = size;
      await settle(t);
      expect(t.takeException(), isNull, reason: '$size');
    }
  });

  testWidgets('right-click marks a film, on a narrow window too', (t) async {
    final s = await boot(t, const WatchSagaPage(id: 'rocky'), size: const Size(520, 900));
    await t.tap(find.byKey(const ValueKey('saga stop tt0075148')), buttons: 2);
    await settle(t);
    await t.tap(find.text('Mark as watched'));
    await settle(t);
    expect(s.watchedVideos('movie', 'tt0075148'), {'tt0075148'});
    expect(find.text('1 of 9 watched'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the row counts, and goes when switched off', (t) async {
    final s = await boot(t, const WatchSagaRow(side: 32));
    expect(find.text('Sagas'), findsNothing, reason: 'off at first: a button of their own');
    s.sagasShown = true;
    await settle(t);
    expect(find.text('Sagas'), findsOneWidget);
    expect(find.text('39 titles'), findsOneWidget);
    expect(find.byKey(const ValueKey('sagas all')), findsOneWidget);
    s.markSaga(WatchSagas.i.of('james-bond')!.titles.first, true);
    await settle(t);
    expect(find.byKey(const ValueKey('saga james-bond')), findsOneWidget, reason: 'begun: first in the row');
    s.sagasShown = false;
    await settle(t);
    expect(find.text('Sagas'), findsNothing);
  });
}

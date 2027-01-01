import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/calendar_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_calendar.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// Your calendar: saved series' episodes and films on the day they come out.

final _now = DateTime(2027, 1, 14, 9);
String _at(int month, int day) => '2027-${'$month'.padLeft(2, '0')}-${'$day'.padLeft(2, '0')}T00:00:00.000Z';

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
      if (path.endsWith('/meta/series/tt9100001.json')) {
        return _json({
          'meta': {
            'id': 'tt9100001',
            'type': 'series',
            'name': 'Northbound',
            'videos': [
              for (final (e, d) in const [(1, 7), (2, 14), (3, 21)]) {'id': 'tt9100001:2:$e', 'season': 2, 'episode': e, 'title': 'Part $e', 'released': _at(1, d)},
            ],
          },
        });
      }
      if (path.endsWith('/meta/movie/tt9000001.json')) {
        return _json({
          'meta': {'id': 'tt9000001', 'type': 'movie', 'name': 'The Glass Orchard', 'released': _at(2, 3)},
        });
      }
      return _json({'metas': <Object>[]});
    });
  });
  tearDown(() => addonHttp = null);

  Future<Store> boot(WidgetTester t, {Size size = const Size(1440, 900), bool save = true}) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vcal');
    final store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      if (save) {
        s.saveToLibrary(const MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound'));
        s.saveToLibrary(const MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard'));
      }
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
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(accentFrom(null)),
          home: Scaffold(body: WatchCalendarPage(now: _now)),
        ),
      ),
    );
    await settle(t);
    return store;
  }

  testWidgets('today is open with its episode, another day shows its own', (t) async {
    await boot(t);
    expect(find.text('Thursday, January 14'), findsOneWidget);
    expect(find.text('S2 E2  ·  Part 2'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('calendar 2027-1-7')));
    await settle(t);
    expect(find.text('S2 E1  ·  Part 1'), findsOneWidget);
    expect(find.text('New season'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('calendar 2027-1-15')));
    await settle(t);
    expect(find.text('Nothing of yours comes out this day.'), findsOneWidget);
  });

  testWidgets('the next month opens on its first day with something', (t) async {
    await boot(t);
    await t.tap(find.byIcon(Icons.chevron_right_rounded));
    await settle(t);
    expect(find.text('Wednesday, February 3'), findsOneWidget);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    await t.tap(find.text('Today').first);
    await settle(t);
    expect(find.text('Thursday, January 14'), findsOneWidget);
  });

  testWidgets('the agenda has what is ahead only, and it fits a narrow window', (t) async {
    await boot(t, size: const Size(520, 800));
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('calendar agenda')));
    await settle(t);
    expect(find.text('S2 E1  ·  Part 1'), findsNothing);
    expect(find.text('S2 E2  ·  Part 2'), findsOneWidget);
    expect(find.text('S2 E3  ·  Part 3'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('with nothing saved, it says how to fill it', (t) async {
    await boot(t, save: false);
    expect(find.text('Nothing on your calendar yet'), findsOneWidget);
  });

  testWidgets('a Kids profile has nothing on it', (t) async {
    final s = await boot(t);
    s.setPin('1234');
    s.switchProfile(s.createProfile('Bea', kids: true)!);
    expect(s.calendarTitles(), isEmpty);
  });
}

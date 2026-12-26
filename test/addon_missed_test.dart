import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/addon_missed.dart';
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_missed.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

const _base = 'https://gone.example.test/SECRETKEY123';
const _link = '$_base/manifest.json';

void main() {
  late Store s;
  late Directory dir;
  var asked = 0;
  http.Response Function() answer = () => http.Response('<html>', 200);

  setUp(() {
    asked = 0;
    answer = () => http.Response('<html>', 200);
    FlutterSecureStorage.setMockInitialValues({});
    addonHttp = MockClient((_) async {
      asked++;
      return answer();
    });
    dir = Directory.systemTemp.createTempSync('miss');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    s.settleMissed({}, {}); // nothing left from the test before
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('one that is not an addon is asked once, not at every sync, and is named', () async {
    for (var k = 0; k < 5; k++) {
      final want = <String, Object?>{_base: _link};
      s.settleMissed(want, {});
      await s.addFromAccount(_base, _link);
      expect(want, hasLength(1), reason: 'it stays on the account');
    }
    expect(asked, 1);
    expect(s.missedAddons.single.site, 'gone.example.test');
    expect(s.missedAddons.single.problem, AddonProblem.notAddon);
    expect(s.pref('addons.not_addon_at'), isNot(contains('SECRET')));
    expect(s.pref('addons.not_addon_at'), isNot(contains('example')));
  });

  test('one that is only down is asked at the next sync', () async {
    answer = () => http.Response('busy', 500);
    await s.addFromAccount(_base, _link);
    await s.addFromAccount(_base, _link);
    expect(asked, 2);
  });

  test('try again asks now, and installs once it answers', () async {
    await s.addFromAccount(_base, _link);
    expect(await s.retryMissed(s.missedAddons.single), AddonProblem.notAddon);
    answer = () => http.Response(jsonEncode({...fakeManifest}..remove('logo')), 200);
    expect(await s.retryMissed(s.missedAddons.single), isNull);
    expect(asked, 3);
    expect(s.missedAddons, isEmpty);
    expect(s.watchAddons(), hasLength(1));
  });

  test('taken off, it leaves the account until someone adds it again', () async {
    await s.addFromAccount(_base, _link);
    s.dropMissed(s.missedAddons.single);
    var want = <String, Object?>{_base: _link, 'other': 'x'};
    s.settleMissed(want, {'other': 'x'});
    expect(want.keys, ['other']);
    s.settleMissed({'other': 'x'}, {'other': 'x'}); // the account no longer has it
    want = {_base: _link, 'other': 'x'}; // put back from another device
    s.settleMissed(want, {'other': 'x'});
    expect(want, hasLength(2));
  });

  testWidgets('the page names its site, never its link', (t) async {
    await t.runAsync(() => s.addFromAccount(_base, _link));
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: MissedAddons()))));
    expect(find.text('gone.example.test'), findsOneWidget);
    expect(find.textContaining('SECRET'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    await t.tap(find.text('Take off my account'));
    await t.pumpAndSettle();
    await t.tap(find.text('Take it off'));
    await t.pumpAndSettle();
    expect(find.text('gone.example.test'), findsNothing);
  });

  test('K League 1 is read where it exists', () {
    expect(leagueList.where((l) => l.name == 'K League 1').single.path, 'tsdb/4689');
  });
}

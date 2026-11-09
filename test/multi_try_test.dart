import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/multi_try_data.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/multi_try.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tiles that play together', () {
    final t0 = DateTime(2026, 11, 4, 20);
    DateTime at(int s) => t0.add(Duration(seconds: s));

    test('two tiles of one source holding a picture for a few seconds are answered once', () {
      final tally = TogetherTally();
      expect(tally.see({1: 2}, at(0)), isEmpty);
      expect(tally.see({1: 2}, at(4)), isEmpty);
      expect(tally.see({1: 2}, at(6)), {1: 2});
      expect(tally.see({1: 2}, at(8)), isEmpty);
    });

    test('a tile dropping out starts the count again', () {
      final tally = TogetherTally();
      tally.see({1: 2}, at(0));
      tally.see({1: 1}, at(4));
      expect(tally.see({1: 2}, at(6)), isEmpty);
      expect(tally.see({1: 2}, at(12)), {1: 2});
    });

    test('one tile alone proves nothing, and a new high is answered again', () {
      final tally = TogetherTally();
      tally.see({1: 1}, at(0));
      expect(tally.see({1: 1}, at(10)), isEmpty);
      tally.see({1: 2}, at(10));
      expect(tally.see({1: 2}, at(16)), {1: 2});
      tally.see({1: 3}, at(16));
      expect(tally.see({1: 3}, at(22)), {1: 3});
    });

    test('sources are counted apart', () {
      final tally = TogetherTally();
      tally.see({1: 1, 2: 1}, at(0));
      expect(tally.see({1: 1, 2: 1}, at(10)), isEmpty);
    });
  });

  group('what an account says, and what worked', () {
    late Store s;
    late Directory dir;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('vtry');
      s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      s.db.execute("INSERT INTO source (id, name, type, stream_limit) VALUES (1, 'Mine', 'xtream', 1)");
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'One', 'One', 0)");
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      s.dispose();
    });

    test('an account that says one is invited to try', () {
      expect(s.multiRoom().worthTrying, isTrue);
      expect(s.multiLimit(1), 1);
    });

    test('two that played together raise the limit, and it is said once', () {
      expect(s.noteWorked(1, 2), 'Your account played 2 at once, so Multi now allows 2.');
      expect(s.multiLimit(1), 2);
      expect(s.streamLimit(1), 1, reason: 'what the provider said stays as it was');
      expect(s.noteWorked(1, 2), isNull);
      expect(s.multiRoom().most, 2);
      expect(s.multiRoom().worthTrying, isFalse);
    });

    test('a limit typed on the source page is never replaced', () {
      s.setLimitByHand(1, 1);
      expect(s.noteWorked(1, 3), isNull);
      expect(s.multiLimit(1), 1);
      expect(s.multiRoom().worthTrying, isFalse);
      expect(s.multiRoom().line(1), contains('You set this account'));
      s.setLimitByHand(1, null);
      expect(s.limitByHand(1), isFalse);
      expect(s.multiLimit(1), isNull);
    });

    test('an account that says nothing stays unknown, since what worked is only a floor', () {
      s.db.execute('UPDATE source SET stream_limit = NULL');
      expect(s.noteWorked(1, 2), isNull);
      expect(s.multiLimit(1), isNull);
      expect(s.multiRoom().most, isNull);
    });

    test('a lower number from a later refresh does not undo what worked', () {
      s.noteWorked(1, 3);
      s.db.execute('UPDATE source SET stream_limit = 2');
      expect(s.multiLimit(1), 3);
      s.db.execute('UPDATE source SET stream_limit = 5');
      expect(s.multiLimit(1), 5);
    });

    test('removing a source forgets what it learned, so a reused id starts fresh', () async {
      s.noteWorked(1, 2);
      s.setLimitByHand(1, 4);
      await s.removeSource(1);
      expect(s.sql("SELECT * FROM pref WHERE name LIKE 'multi.%'"), isEmpty);
    });
  });

  test('the tile wording is one Vesper words itself', () {
    expect(isWordedFailure(tileLimitText), isTrue);
    expect(tileLimitText, isNot(contains('—')));
  });

  group('the page and its question', () {
    late Store s;
    late Directory dir;

    Future<void> open(WidgetTester t, {int? limit, bool byHand = false, int? worked, Widget? home}) async {
      tvMode = false;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1500, 900);
      addTearDown(t.view.reset);
      dir = Directory.systemTemp.createTempSync('vtryui');
      s = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          s.dispose();
        });
      });
      s.db.execute("INSERT INTO source (id, name, type, stream_limit) VALUES (1, 'Mine', 'xtream', ?)", [limit]);
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'One', 'One', 0)");
      if (byHand) s.setLimitByHand(1, limit);
      if (worked != null) s.noteWorked(1, worked);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: home ?? const MultiviewScreen()))));
      await t.pump();
    }

    testWidgets('one stream invites a second channel rather than turning people away', (t) async {
      await open(t, limit: 1);
      expect(find.text(tryTitle), findsOneWidget);
      expect(find.textContaining("can't"), findsNothing);
      expect(find.textContaining('won'), findsNothing);
    });

    testWidgets('one stream set by hand is left alone', (t) async {
      await open(t, limit: 1, byHand: true);
      expect(find.text(tryTitle), findsNothing);
      expect(find.textContaining('You set this account'), findsOneWidget);
    });

    testWidgets('once two have worked, the page gives that number instead', (t) async {
      await open(t, limit: 1, worked: 2);
      expect(find.text(tryTitle), findsNothing);
      expect(find.textContaining('allows 2 at a time'), findsOneWidget);
    });

    Widget asker(bool tryIt) => Builder(
      builder: (c) => TextButton(onPressed: () => askPastLimit(c, name: 'Mine', limit: 1, total: 2, tryIt: tryIt), child: const Text('ask')),
    );

    testWidgets('past one stream the question is worded as a try', (t) async {
      await open(t, limit: 1, home: asker(true));
      await t.tap(find.text('ask'));
      await t.pumpAndSettle();
      expect(find.text('Try one more stream?'), findsOneWidget);
      expect(find.text('Try it'), findsOneWidget);
      expect(find.text('Over your stream limit'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
    });

    testWidgets('a limit set by hand keeps the warning and Add anyway', (t) async {
      await open(t, limit: 1, home: asker(false));
      await t.tap(find.text('ask'));
      await t.pumpAndSettle();
      expect(find.text('Over your stream limit'), findsOneWidget);
      expect(find.text('Add anyway'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
    });
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

void main() {
  group('what an account allows', () {
    test('one stream in all is worth a try, not a refusal', () {
      expect(multiRoomFrom([1]).worthTrying, isTrue);
      expect(multiRoomFrom([3]).single, isFalse);
    });

    test('two accounts of one stream each can still run two tiles', () {
      expect(multiRoomFrom([1, 1]).most, 2);
      expect(multiRoomFrom([1, 1]).single, isFalse);
    });

    test('an account that says nothing leaves it unknown, and never claims Multi fails', () {
      for (final limits in [<int?>[], <int?>[null], <int?>[1, null], <int?>[0]]) {
        expect(multiRoomFrom(limits).most, isNull);
        expect(multiRoomFrom(limits).single, isFalse);
      }
    });

    test('the line counts what the page is asking for', () {
      expect(const MultiRoom(4).line(2), contains('allows 4 at a time'));
      expect(const MultiRoom(2).line(4), contains('Only 2 of these tiles'));
      expect(const MultiRoom(null).line(2), contains("doesn't say"));
    });
  });

  group('channel up and down in a list', () {
    late Store s;
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vzap');
      s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Mine', 'm3u')");
      for (var i = 1; i <= 4; i++) {
        s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, seen_at) VALUES (?, 1, 'live', ?, ?, ?, 0)", ['c$i', i, 'Channel $i', 'Channel $i']);
      }
      s.toggleStar('c1');
      s.toggleStar('c3');
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      s.dispose();
    });

    test('all channels walks everything', () {
      expect(s.neighbourChannel('c1', 1), 'c2');
    });

    test('a favorites folder skips what is not in it, and goes round', () {
      const stars = ChannelView(starred: true);
      final both = {s.neighbourChannel('c1', 1, within: stars), s.neighbourChannel('c1', -1, within: stars)};
      expect(both, {'c3'});
      expect(s.neighbourChannel('c3', 1, within: stars), 'c1');
    });

    test('one favorite has nowhere to go', () {
      s.toggleStar('c3');
      expect(s.neighbourChannel('c1', 1, within: const ChannelView(starred: true)), isNull);
    });
  });

  group('the page', () {
    late Store s;
    late Directory dir;

    Future<void> open(WidgetTester t, {required String type, int? limit, bool channels = true}) async {
      tvMode = false;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1500, 900);
      addTearDown(t.view.reset);
      dir = Directory.systemTemp.createTempSync('vmulti');
      s = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          s.dispose();
        });
      });
      s.db.execute('INSERT INTO source (id, name, type, stream_limit) VALUES (1, ?, ?, ?)', ['Mine', type, limit]);
      if (channels) s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'One', 'One', 0)");
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: MultiviewScreen()))));
      await t.pump();
    }

    testWidgets('an account of one stream is invited to try a second channel', (t) async {
      await open(t, type: 'xtream', limit: 1);
      expect(find.textContaining('Try Multi'), findsOneWidget);
    });

    testWidgets('an account of several streams is told how many', (t) async {
      await open(t, type: 'xtream', limit: 4);
      expect(find.textContaining('Try Multi'), findsNothing);
      expect(find.textContaining('allows 4 at a time'), findsOneWidget);
    });

    testWidgets('a provider that says nothing is reported as that', (t) async {
      await open(t, type: 'xtream');
      expect(find.textContaining('Try Multi'), findsNothing);
      expect(find.textContaining("doesn't say"), findsOneWidget);
    });

    testWidgets('a local file has no limit to report', (t) async {
      await open(t, type: 'file', limit: 1);
      expect(find.textContaining('Try Multi'), findsNothing);
    });
  });
}

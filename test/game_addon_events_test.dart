import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/sports_data.dart' show gameAddonAutoPref, gameBackSportsPref;
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/game_addon_events.dart';
import 'package:vesper/screens/game_addon_preview.dart';
import 'package:vesper/screens/game_entry.dart';
import 'package:vesper/screens/watch/watch_go.dart' show watchGoPath;
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';

// A game's page, its addons (the owner, 2026-12-27): in his own order, whichever answers first or was played last;
// one click plays it in the preview and marks it green, another goes full screen.

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Map<String, Object> _manifest(String name) => {
  'id': 'test.$name',
  'version': '1.0.0',
  'name': name,
  'description': '',
  'types': ['tv'],
  'resources': ['catalog', 'stream'],
  'catalogs': [
    {'type': 'tv', 'id': 'live', 'name': 'Live'},
  ],
};

void main() {
  late Completer<void> slow;

  setUp(() {
    slow = Completer<void>();
    clearStreamCache();
    addonPreviews.value = const {};
    addonHttp = MockClient((r) async {
      final path = Uri.decodeComponent(r.url.path);
      final first = r.url.host.startsWith('one');
      if (path.endsWith('/manifest.json')) return _json(_manifest(first ? 'Sports Streams' : 'Other Sports'));
      if (path.contains('/catalog/')) {
        if (first) await slow.future;
        return _json({
          'metas': [
            // the other lists it twice, the first with nothing to play
            if (!first) {'id': 'two0', 'type': 'tv', 'name': 'Los Angeles Lakers at Boston Celtics'},
            {'id': first ? 'one1' : 'two1', 'type': 'tv', 'name': 'Boston Celtics vs Los Angeles Lakers'},
          ],
        });
      }
      if (path.contains('/stream/')) {
        if (path.contains('two0')) return _json({'streams': <Object>[]});
        final id = path.contains('one1') ? 'one1' : 'two1';
        if (first != (id == 'one1')) return _json({'streams': <Object>[]});
        return _json({
          'streams': [
            {'name': 'HD', 'url': 'https://cdn.example.test/$id'},
          ],
        });
      }
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  testWidgets('the order is the person\'s, a click previews and marks it, another goes full screen', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vgae');
    final s = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://one.example.test/k/manifest.json');
      await s.addAddon('https://two.example.test/k/manifest.json');
      return s;
    }))!;
    const g = {'id': 'NBA:1', 'home': 'Boston Celtics', 'away': 'Los Angeles Lakers', 'home_short': 'BOS', 'away_short': 'LAL', 'state': 'in'};
    String? went;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => Scaffold(body: GameAddonEvents(g, onOpen: () {}))),
        GoRoute(path: '/watch/go/:type/:id', builder: (_, st) {
          went = st.pathParameters['id'];
          return const Text('Full screen');
        }),
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => s.dispose());
      dir.deleteSync(recursive: true);
    });
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    List<String> names() => [for (final w in t.widgetList<AddonEventRow>(find.byType(AddonEventRow))) w.e.addonName];
    List<bool> on() => [for (final w in t.widgetList<AddonEventRow>(find.byType(AddonEventRow))) w.playing];

    await t.pumpWidget(StoreScope(store: s, child: MaterialApp.router(theme: buildTheme(Color(accents[defaultAccent]!)), routerConfig: router)));
    await settle();
    expect(names(), ['Other Sports'], reason: 'shown as it answers');
    slow.complete();
    await settle();
    expect(names(), ['Sports Streams', 'Other Sports']);

    await t.tap(find.text('Other Sports'));
    await settle();
    expect(addonPreviews.value['NBA:1']?.url, 'https://cdn.example.test/two1');
    expect(names(), ['Sports Streams', 'Other Sports'], reason: 'the one played last stays where it is');
    expect(addonPreviews.value['NBA:1']?.streams.length, 1, reason: 'full screen carries on with it and its others');
    expect(addonPreviews.value['NBA:1']?.meta?.id, 'two1');
    expect(addonPreviewFull('NBA:1'), isFalse, reason: 'no preview is on screen here: by its page');
    expect(on(), [false, true]);
    expect(find.text('In preview'), findsOneWidget);
    expect(went, isNull);

    await t.tap(find.text('Sports Streams'));
    await settle();
    expect(on(), [true, false], reason: 'only the one that plays');

    await t.tap(find.text('Sports Streams'));
    await settle();
    expect(went, 'one1');

    // full screen, its source played, and another taken there: the preview goes on with that one after
    addonPlaysFull('one1', 'https://cdn.example.test/one1', path: watchGoPath('tv', 'one1', from: 1));
    addonPlaysFull('one1', 'https://cdn.example.test/one1-b');
    expect(addonPreviews.value['NBA:1']?.url, 'https://cdn.example.test/one1-b');
    addonPlaysFull('else', 'https://cdn.example.test/x');
    expect(addonPreviews.value['NBA:1']?.url, 'https://cdn.example.test/one1-b');
  });

  testWidgets('with the setting on, a game pressed goes straight into its first addon; Back: its page, or skips it', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vgaf');
    final s = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://one.example.test/k/manifest.json');
      await s.addAddon('https://two.example.test/k/manifest.json');
      s.setPref(gameAddonAutoPref, '1');
      return s;
    }))!;
    void game(String state) => s.db.execute(
      "INSERT OR REPLACE INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks, sport, kind) VALUES ('NBA:1','NBA','Boston Celtics','Los Angeles Lakers','','','1','2',?,'Q3',?,'','Basketball','team')",
      [state, DateTime.now().millisecondsSinceEpoch ~/ 1000],
    );
    game('pre');
    final went = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Sports here')),
        GoRoute(path: '/game/:id', builder: (_, st) => Scaffold(body: GameEntry(id: st.pathParameters['id']!))),
        GoRoute(path: '/watch/play', builder: (_, st) {
          went.add((st.extra! as WatchPlayArgs).videoId);
          return const Text('Full screen');
        }),
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => s.dispose());
      dir.deleteSync(recursive: true);
    });
    Future<void> settle([int n = 6]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pumpWidget(StoreScope(store: s, child: MaterialApp.router(theme: buildTheme(Color(accents[defaultAccent]!)), routerConfig: router)));
    unawaited(router.push('/game/NBA:1'));
    await settle();
    expect(find.byType(GameScreen), findsOneWidget, reason: 'not on yet: its page');
    router.pop();
    await settle();

    game('in');
    unawaited(router.push('/game/NBA:1'));
    await settle();
    expect(find.text('Opening the game'), findsOneWidget, reason: 'Loading from the press, the first of the list not answering yet');
    expect(went, isEmpty);
    slow.complete();
    await settle();
    expect(went.toSet(), {'one1'}, reason: 'the first of the list, not the first to answer');
    await settle(12);
    expect(addonPreviews.value['NBA:1']?.meta?.id, 'one1', reason: 'kept for the preview');
    addonPreviews.value = const {}; // no real player in a test
    router.pop();
    await settle();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('Opening the game'), findsNothing);
    router.pop();
    await settle();

    s.setPref(gameBackSportsPref, '1');
    went.clear();
    unawaited(router.push('/game/NBA:1'));
    await settle(16);
    expect(went.toSet(), {'one1'});
    router.pop();
    await settle();
    expect(find.text('Sports here'), findsOneWidget, reason: 'its page skipped');
    expect(find.byType(GameScreen), findsNothing);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/addon_missed.dart';
import 'package:vesper/core/popout_wire.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/game_addon_events.dart';
import 'package:vesper/screens/game_window.dart';
import 'package:vesper/screens/sports_board_drag.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';

class _Link implements PopLink {
  final sent = <PopMsg>[];
  final say = StreamController<PopMsg>();
  @override
  Stream<PopMsg> get messages => say.stream;
  @override
  void send(PopMsg m) => sent.add(m);
  @override
  void kill() {}
  List<String?> get urls => [for (final m in sent) if (m.type == PopTo.open) m.text('url')];
}

const _base = 'https://live.example.test/KEY';
const _game = {'id': 'g1', 'sport': 'Soccer', 'league': 'Premier League', 'home': 'Aston Villa', 'away': 'Leeds United', 'state': 'in'};

void main() {
  late Store s;
  late Directory dir;
  late _Link link;
  var listed = 'Aston Villa vs Leeds United';

  setUp(() async {
    listed = 'Aston Villa vs Leeds United';
    FlutterSecureStorage.setMockInitialValues({});
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      Object? body;
      if (path.endsWith('/manifest.json')) {
        body = {
          'id': 'test.live', 'version': '1.0.0', 'name': 'Live Test', 'description': 'x', 'types': ['tv'],
          'resources': ['catalog', 'meta', 'stream'],
          'catalogs': [{'type': 'tv', 'id': 'live', 'name': 'Live'}],
        };
      } else if (path.contains('/catalog/')) {
        body = {'metas': [{'id': 'ev1', 'type': 'tv', 'name': listed}]};
      } else if (path.contains('/stream/')) {
        body = {'streams': [{'name': 'A 1080p', 'title': '1080p', 'url': 'https://cdn.example.test/a.m3u8'}, {'name': 'B 720p', 'title': '720p', 'url': 'https://cdn.example.test/b.m3u8'}]};
      }
      return body == null ? http.Response('no', 404) : http.Response(jsonEncode(body), 200);
    });
    dir = Directory.systemTemp.createTempSync('gw');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    await s.addFromAccount(_base, '$_base/manifest.json');
    gameWindowsChoice = true;
    startGameWindow = () async => link = _Link();
  });
  tearDown(() {
    gameWindowsChoice = null;
    startGameWindow = PopChild.start;
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  Widget app(Widget child) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.green), home: Scaffold(body: Center(child: SizedBox(width: 500, child: child)))));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('a right click on a game opens it in a window of its own, from the first addon that has it', (t) async {
    await t.pumpWidget(app(BoardDrag(g: _game, onDrop: (_) {}, child: const SizedBox(height: 90, child: Text('the game')))));
    await t.tap(find.text('the game'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Take off Premier League'), findsOneWidget);
    await t.tap(find.text('Open in another window'));
    await settle(t);
    expect(link.urls, ['https://cdn.example.test/a.m3u8']);
    expect(link.sent.single.flag('game'), isTrue);
    expect(link.sent.single.text('title'), 'Aston Villa v Leeds United');

    // the first doesn't play: the next one; then none, and the window goes, with a word here
    link.say.add(const PopMsg(PopFrom.failed));
    await settle(t);
    expect(link.urls.last, 'https://cdn.example.test/b.m3u8');
    link.say.add(const PopMsg(PopFrom.failed));
    await settle(t);
    expect(link.sent.last.type, PopTo.close);
    expect(find.textContaining('did not play'), findsOneWidget);

    // where it was left is where the next one opens
    link.say.add(const PopMsg(PopFrom.place, {'x': 2600.0, 'y': 80.0, 'w': 640.0, 'h': 360.0}));
    link.say.add(const PopMsg(PopFrom.closed));
    await settle(t);
    await t.runAsync(() => openGameWindow(s, 'x', 'https://cdn.example.test/c.m3u8'));
    expect(link.sent.single.data['place'], [2600.0, 80.0, 640.0, 360.0]);
  });

  testWidgets('no addon with the game says so', (t) async {
    listed = 'Chelsea vs Everton';
    var started = false;
    startGameWindow = () async {
      started = true;
      return link = _Link();
    };
    late BuildContext at;
    await t.pumpWidget(app(Builder(builder: (c) {
      at = c;
      return const SizedBox();
    })));
    unawaited(gameInWindow(at, _game));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(started, isFalse);
    expect(find.textContaining('None of your addons has'), findsOneWidget);
  });

  testWidgets("a right click on an addon in the game's page", (t) async {
    await t.pumpWidget(app(GameAddonEvents(_game, onOpen: () {})));
    await settle(t);
    await t.tap(find.text('Live Test'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    await t.tap(find.text('Open in another window'));
    await settle(t);
    expect(link.urls, ['https://cdn.example.test/a.m3u8']);
  });
}

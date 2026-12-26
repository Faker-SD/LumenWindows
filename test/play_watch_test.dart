import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_kit/media_kit.dart' hide Playable;
import 'package:vesper/core/check_up.dart';
import 'package:vesper/core/data/upkeep_data.dart';
import 'package:vesper/core/engine.dart';
import 'package:vesper/core/play_log.dart';
import 'package:vesper/core/play_watch.dart';
import 'package:vesper/core/playback.dart';
import 'package:vesper/core/store.dart' show Playable;
import 'package:vesper/core/updates.dart';
import 'package:vesper/screens/check_lumen.dart';
import 'package:vesper/ui/look.dart';

class _Stream implements PlayerStream {
  _Stream(this.position, this.buffering);
  @override
  final Stream<Duration> position;
  @override
  final Stream<bool> buffering;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Player implements Playback {
  final at = StreamController<Duration>.broadcast(sync: true), wait = StreamController<bool>.broadcast(sync: true);
  @override
  late final PlayerStream stream = _Stream(at.stream, wait.stream);
  @override
  PlayerState state = const PlayerState(playing: true);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Engine implements Engine {
  @override
  final _Player player = _Player();
  @override
  final status = ValueNotifier<String?>(null);
  @override
  final failed = ValueNotifier<bool>(false);
  @override
  Playable? current;
  @override
  int reconnects = 0;
  void open(String url, {bool live = false}) {
    current = Playable(url, live, 'A title');
    status.value = 'Opening';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  var kept = '';
  setUp(() {
    PlayLog.i.gaveUp();
    kept = '';
    PlayLog.i
      ..read = (() => kept)
      ..write = ((t) => kept = t);
  });

  test('a title opens, goes on to another source, and closes', () async {
    final e = _Engine();
    PlayWatch.on(e, addon: (u) => u.contains('one') ? 'One' : 'Two');
    PlayWatch.on(e); // twice is once
    e.open('https://one.test/joe/1.mkv');
    expect(PlayLog.i.nowText, startsWith('film from One, not open after'));
    e.status.value = null;
    e.failed.value = true;
    expect(PlayLog.i.all.single.failed, isTrue);
    e.failed.value = false;
    e.open('https://two.test/joe/1.mkv');
    e.player.at.add(Duration.zero);
    expect(PlayLog.i.nowText, contains('not open'));
    e.player.at.add(const Duration(milliseconds: 40));
    expect(PlayLog.i.nowText, startsWith('film from Two, opened in'));
    expect(PlayWatch.lines.first, startsWith('player: playing'));
    await e.player.at.close();
    await Future<void>.delayed(Duration.zero);
    expect(PlayLog.i.all.map((t) => (t.addon, t.failed)), [('One', true), ('Two', false)]);
    expect(kept, isNot(contains('joe')));
  });

  test('a player closing late says nothing of the one after it', () async {
    final a = _Engine(), b = _Engine();
    PlayWatch.on(a);
    PlayWatch.on(b);
    a.open('https://one.test/1');
    a.player.at.add(const Duration(milliseconds: 40));
    b.open('https://two.test/1', live: true);
    b.player.at.add(const Duration(milliseconds: 40));
    await a.player.at.close();
    await Future<void>.delayed(Duration.zero);
    expect(PlayLog.i.nowText, startsWith('channel, opened in'));
  });

  test('the report says how things played', () {
    final r = buildReport(version: '1', system: 'x', sources: {}, library: {}, logLines: const [], plays: 'film: 1 tried');
    expect(r.indexOf('film: 1 tried'), lessThan(r.indexOf('Recent log')));
  });

  test('a version being tried is offered only to those who asked for it', () async {
    Map<String, Object?> feed(String v) => {'version': v, 'notes': '', 'windows': {'url': 'https://x.test/a.exe', 'sha256': 'a' * 64, 'size': 1}};
    var test = http.Response(jsonEncode(feed('3.9')), 200);
    final c = MockClient((r) async => r.url.path.endsWith('-test.json') ? test : http.Response(jsonEncode(feed('3.8')), 200));
    Future<String?> got(String now) async => (await checkForUpdate(client: c, current: now, platform: 'windows'))?.version;
    expect(await got('3.7'), '3.8');
    updateEarly = () async => true;
    addTearDown(() => updateEarly = () async => false);
    expect(await got('3.7'), '3.9');
    expect(await got('3.9'), isNull);
    test = http.Response('gone', 404);
    expect(await got('3.7'), '3.8');
    test = http.Response(jsonEncode(feed('3.6')), 200);
    expect(await got('3.7'), '3.8', reason: 'an old test never hides the newest');
  });

  testWidgets('Check Lumen says what is wrong and names it', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(accentFrom(null)),
      home: Scaffold(
        body: CheckLumenDialog(
          net: () async => const CheckLine(CheckHow.ok, CheckKind.net, 'Internet', checkOk),
          ask: () => [() async => checkListCode('My TV', 403), () async => const CheckLine(CheckHow.ok, CheckKind.addon, 'Films', checkOk)],
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('It\'s a Live TV list, not Lumen'), findsOneWidget);
    expect(find.text('My TV'), findsOneWidget);
    expect(find.text('The provider turned Lumen away'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
  });
}

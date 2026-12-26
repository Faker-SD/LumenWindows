import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/check_up.dart';
import 'package:vesper/core/play_log.dart';

void main() {
  late PlayLog log;
  var now = 1800000000000, kept = '';
  setUp(() {
    kept = '';
    log = PlayLog(clock: () => now)
      ..read = (() => kept)
      ..write = ((t) => kept = t);
  });
  void after(int s) => now += s * 1000;

  void fail(String url) {
    log.asked('film', 'A', url);
    after(20);
    log.gaveUp();
  }

  test('a try is timed, its stops counted, and moving by hand is no stop', () {
    log.asked('film', 'My | add-on', 'https://one.example.test/joe/s3cret/1.mkv');
    after(2);
    log.asked('film', 'My | add-on', 'https://one.example.test/joe/s3cret/1.mkv'); // a retry
    after(1);
    log.playing();
    after(60);
    log.loading();
    after(4);
    log.playing();
    log.moved();
    after(1);
    log.loading();
    after(5);
    log.playing();
    expect(log.nowText, contains('opened in 3.0 s, stopped to load 1 times'));
    log.left();
    final t = log.all.single;
    expect((t.openMs, t.stops, t.stoppedMs), (3000, 1, 4000));
    for (final gone in ['example', 'joe', 's3cret', 'mkv']) {
      expect(kept, isNot(contains(gone)));
    }
    expect(log.summary, startsWith('film: 1 tried, 0 never opened; opened in 3.0 s'));
  });

  test('left at once says nothing; left after a wait is a failure', () {
    log.asked('film', 'A', 'https://a.test/1');
    after(3);
    log.left();
    expect(log.all, isEmpty);
    log.asked('film', 'A', 'https://a.test/1');
    after(15);
    log.left();
    expect(log.all.single.failed, isTrue);
  });

  test('a server that keeps failing goes last, the rest in their order, and comes back once well', () {
    const list = ['https://bad.test/1', 'https://good.test/2', 'https://bad.test/3', 'https://other.test/4'];
    List<String> order() => log.badLast(list, (_) => 'A', (u) => u);
    fail(list[0]);
    fail(list[2]);
    expect(order(), list, reason: 'two tries say nothing');
    fail(list[0]);
    expect(order(), [list[1], list[3], list[0], list[2]]);
    expect(log.badLast(list, (_) => 'B', (u) => u), list, reason: 'another add-on is not blamed');
    for (var i = 0; i < 4; i++) {
      log.asked('film', 'A', list[0]);
      after(2);
      log.playing();
      log.left();
    }
    expect(order(), list);
  });

  test('old tries are forgotten, and the log never grows past its most', () {
    for (var i = 0; i < 100; i++) {
      fail('https://bad.test/$i');
    }
    expect(log.all, hasLength(PlayLog.most));
    now += const Duration(days: 15).inMilliseconds;
    expect(log.summary, isEmpty);
    expect(log.badLast(['https://bad.test/1', 'https://x.test/1'], (_) => 'A', (u) => u).first, 'https://bad.test/1');
  });

  group('Check Lumen', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1800000000000);
    test('says what an account is in plain words', () {
      String said(Map<String, Object?> i) => checkXtream('L', i, at).said;
      expect(said({'auth': 1, 'status': 'Active', 'exp_date': '${1800000000 + 86400 * 90}'}), checkOk);
      expect(said({'auth': 0}), contains('password'));
      expect(said({'auth': 1, 'status': 'Expired'}), contains('expired'));
      expect(said({'auth': 1, 'status': 'Banned'}), contains('switched off'));
      expect(said({'auth': 1, 'status': 'Active', 'exp_date': 1800000000 + 86400 * 3 + 60}), 'Working. It ends in 3 days');
      expect(said({'auth': 1, 'status': 'Active', 'max_connections': '1', 'active_cons': '1'}), contains('1 of 1'));
      expect(checkXtream('L', null, at).how, CheckHow.bad);
    });

    test('no internet: nothing else is asked', () async {
      final told = <CheckLine>[];
      var asked = 0;
      await checkAll(
          net: () => checkNet(['https://a.test'], client: MockClient((_) async => throw http.ClientException('down'))),
          ask: [() async => throw ++asked],
          told: told.add);
      expect(asked, 0);
      expect(checkSum(told), 'It\'s your internet');
    });
  });
}

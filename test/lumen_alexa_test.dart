import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/lights/lights.dart';
import 'package:vesper/core/lights/lights_monkey.dart';
import 'package:vesper/core/sync/lumen_sync.dart';
import 'package:vesper/core/sync/vesper_account.dart';

import 'quiet_store.dart';

void main() {
  test('Alexa from one device to another by the account, never readable there', () async {
    FlutterSecureStorage.setMockInitialValues({});
    forgetAccountSession();
    final dir = Directory.systemTemp.createTempSync('alexa');
    var good = 'monkey-token';
    Monkey.client = MockClient((r) async => r.headers['Authorization'] != 'Bearer $good'
        ? http.Response('{}', 401)
        : http.Response(jsonEncode({'data': [for (final (id, n) in [('a', 'Movie starts'), ('b', 'Movie paused'), ('c', 'Movie ends')]) {'id': id, 'name': n, 'capability': 'routines'}]}), 200));
    accountHttp = MockClient((r) async => http.Response(jsonEncode({'access_token': 'tok', 'refresh_token': 'ref', 'expires_in': 3600, 'user': {'id': 'u1', 'email': 'a@b.c'}}), 200));
    Map? row;
    final server = MockClient((r) async {
      if (r.method == 'POST') {
        for (final x in jsonDecode(r.body) as List) {
          if ((x as Map)['key'] == 'alexa') row = x;
        }
        return http.Response('', 201);
      }
      return http.Response(jsonEncode([if (row != null && r.url.query.contains('eq.alexa')) {'value': row!['value']}]), 200);
    });
    final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    s.setSyncServer('https://x.supabase.co', 'k' * 40);
    LumenSync? sync;
    try {
      await http.runWithClient(() async {
        expect(await s.signIn('a@b.c', 'secret1'), isNull);
        final a = sync = LumenSync.start(s), l = Lights.i;
        await l.load();
        expect(await a.alexaTake(), contains('No Alexa on your account yet'));
        expect(await l.connectAlexa(good), isNull);
        await l.put(Lights.moments[1], ''); // nothing in a pause
        // connected before the account kept it: the sync sends it by itself
        await a.syncNow();
        expect(row, isNotNull);
        expect(jsonEncode(row), isNot(contains(good)));
        await l.forgetAlexa();
        expect(await a.alexaTake(), isNull);
        expect(l.alexaForTv, {'token': good, 'start': 'a', 'pause': '', 'end': 'c'});
        await l.forgetAlexa();
        good = 'another';
        expect(await a.alexaTake(), contains('no longer works'));
        await s.writeSecret(lumenCodeSecret, 'another password');
        expect(await a.alexaTake(), contains('locked with your password'));
      }, () => server);
    } finally {
      sync?.clock.stop();
      Monkey.client = null;
      accountHttp = null;
      s.dispose();
      dir.deleteSync(recursive: true);
    }
  });
}

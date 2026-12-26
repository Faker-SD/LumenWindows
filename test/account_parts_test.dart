import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/sync/lumen_parts.dart';

void main() {
  late Map<String, (String, Object?)> server;
  late List<List<String>> came;
  late AccountParts parts;

  setUp(() {
    server = {'progress': ('1', ['a']), 'prefs': ('1', {'x': 1}), 'seen': ('1', {'v': {}})};
    came = [];
    parts = AccountParts(
      client: MockClient((r) async {
        final q = r.url.queryParametersAll;
        if (q['select']!.single == 'key,updated_at') {
          expect(q['key'], ['not.like.snap:*', 'not.like.device:*']);
          return http.Response(jsonEncode([for (final e in server.entries) {'key': e.key, 'updated_at': e.value.$1}]), 200);
        }
        final names = [for (final m in RegExp('"([^"]+)"').allMatches(q['key']!.single)) m[1]!];
        came.add(names);
        return http.Response(jsonEncode([for (final n in names) {'key': n, 'value': server[n]!.$2, 'updated_at': server[n]!.$1}]), 200);
      }),
    );
  });

  Future<Map<String, Object?>> read([String user = 'me']) => parts.read(user, 'https://lumen.test', const {});

  test('all of it the first time, then only what changed', () async {
    expect((await read()).keys, server.keys);
    expect(parts.moved, isTrue);
    expect(await read(), hasLength(3));
    expect(parts.moved, isFalse);
    server['progress'] = ('2', ['b', 'a']);
    expect((await read())['progress'], ['b', 'a']);
    expect(parts.moved, isTrue);
    expect(came, [['progress', 'prefs', 'seen'], ['progress']]);
  });

  test('a part taken off the account goes here too', () async {
    await read();
    server.remove('seen');
    expect(await read(), isNot(contains('seen')));
    expect(parts.moved, isTrue);
  });

  test("another account never sees the last one's", () async {
    await read();
    server = {'prefs': ('1', {'x': 2})};
    expect(await read('other'), {'prefs': {'x': 2}});
    expect(came.last, ['prefs']);
  });
}

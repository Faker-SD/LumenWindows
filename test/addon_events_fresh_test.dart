import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/addon_events.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/addon_missed.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

const _base = 'https://live.example.test';

/// A live addon's kept list from earlier: the games on now are asked for, not only at the next look.
void main() {
  late Store s;
  late Directory dir;
  var games = <String>[];
  var down = false;

  setUp(() {
    down = false;
    FlutterSecureStorage.setMockInitialValues({});
    addonHttp = MockClient((r) async {
      if (r.url.path.endsWith('manifest.json')) {
        return http.Response(jsonEncode({'id': 'x.live', 'version': '1.0.0', 'name': 'Live', 'description': '', 'resources': ['catalog', 'stream'], 'types': ['tv'], 'catalogs': [{'type': 'tv', 'id': 'now', 'name': 'Live Now'}]}), 200);
      }
      if (down) return http.Response('busy', 500);
      return http.Response(jsonEncode({'metas': [for (final g in games) {'id': g, 'type': 'tv', 'name': g}]}), 200);
    });
    dir = Directory.systemTemp.createTempSync('fresh');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<List<String>> found() async => [for (final e in await addonEventsFor(s, home: 'Hull City', away: 'Liverpool')) e.meta.name];

  test('a game begun since the list was kept is found the first time', () async {
    await s.addFromAccount(_base, '$_base/manifest.json');
    games = ['Lakers vs Celtics'];
    expect(await found(), isEmpty);
    games = ['LIVE: Hull City vs. Liverpool'];
    expect(await found(), isEmpty, reason: 'kept two minutes');
    s.db.execute('UPDATE addon_cache SET fetched_at = fetched_at - 3600');
    expect(await found(), ['LIVE: Hull City vs. Liverpool']);
  });

  test('an addon down for a moment keeps what it had', () async {
    await s.addFromAccount(_base, '$_base/manifest.json');
    games = ['Hull City vs Liverpool'];
    expect(await found(), hasLength(1));
    s.db.execute('UPDATE addon_cache SET fetched_at = fetched_at - 3600');
    down = true;
    expect(await found(), hasLength(1));
  });
}

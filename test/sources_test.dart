import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/source_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart' show safeImportError;
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/sources/portal_client.dart';
import 'package:vesper/core/sources/tuner_client.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

// Made-up values. Rule 4: nothing here is a real login, and every server is a
// fake on this machine. Nothing below has ever met a real portal or tuner.
const _mac = '00:1A:79:AB:CD:EF';
const _token = 'fixture-token';

String _stamp(int s) {
  final d = DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
  String t(int v) => '$v'.padLeft(2, '0');
  return '${d.year}${t(d.month)}${t(d.day)}${t(d.hour)}${t(d.minute)}${t(d.second)} +0000';
}

String _guideXml(String id, String name, {int programmes = 2}) {
  final now = nowS();
  final body = StringBuffer('<tv><channel id="$id"><display-name>$name</display-name></channel>');
  for (var i = 0; i < programmes; i++) {
    body.write('<programme start="${_stamp(now + i * 600 - 60)}" stop="${_stamp(now + (i + 1) * 600 - 60)}" channel="$id"><title>Show $i</title></programme>');
  }
  return '$body</tv>';
}

/// A small local server. Each request is written down, and [routes] answers by path.
class _Fake {
  _Fake(this.server);
  final HttpServer server;
  final hits = <HttpRequest>[];
  final seen = <String>[];
  Map<String, Object> routes = {};
  String get base => 'http://localhost:${server.port}';

  static Future<_Fake> start() async {
    final f = _Fake(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    f.server.listen((r) async {
      f.hits.add(r);
      f.seen.add(r.uri.path);
      final out = f.routes[r.uri.path];
      if (out == null) {
        r.response.statusCode = 404;
      } else if (out is int) {
        r.response.statusCode = out;
      } else if (out is String Function(HttpRequest)) {
        r.response.write(out(r));
      } else {
        r.response.write(out is String ? out : jsonEncode(out));
      }
      await r.response.close();
    });
    return f;
  }

  Future<void> stop() => server.close(force: true);
}

/// The portal protocol as far as Vesper reads it. [cmd] sets each channel's
/// command, so a test can hand out one that holds a token.
String Function(HttpRequest) _portal({String Function(int id)? cmd, bool refuse = false, int status = 0}) {
  return (r) {
    final q = r.uri.queryParameters;
    final cookie = r.headers.value('cookie') ?? '';
    final signedIn = r.headers.value('authorization') == 'Bearer $_token';
    if (q['action'] == 'handshake') return jsonEncode({'js': {'token': _token, 'random': 'x'}});
    if (!signedIn || !cookie.contains('mac=$_mac') || refuse) return jsonEncode({'js': {'id': null}});
    switch (q['action']) {
      case 'get_profile':
        return jsonEncode({'js': {'id': 7, 'status': status, 'expire_billing_date': '2031-02-03 00:00:00'}});
      case 'get_genres':
        return jsonEncode({'js': [{'id': '*', 'title': 'All'}, {'id': '1', 'title': 'News'}, {'id': '2', 'title': 'Sports'}]});
      case 'get_all_channels':
        String c(int id) => cmd?.call(id) ?? 'ffmpeg http://localhost/ch/${id}_';
        return jsonEncode({'js': {'data': [
          {'id': '11', 'name': 'Alpha One HD', 'number': '1', 'tv_genre_id': '1', 'logo': '/misc/a.png', 'xmltv_id': 'alpha.one', 'cmd': c(11)},
          {'id': '12', 'name': 'Beta Sport', 'number': '2', 'tv_genre_id': '2', 'logo': '', 'xmltv_id': '', 'cmd': c(12)},
        ]}});
      case 'create_link':
        final id = RegExp(r'/ch/(\d+)').firstMatch(q['cmd'] ?? '')?[1];
        return jsonEncode({'js': {'cmd': 'ffmpeg http://stream.fixture.test/live/$id?play_token=abc'}});
    }
    return jsonEncode({'js': null});
  };
}

void main() {
  group('private addresses', () {
    test('private ranges and names are spotted', () {
      for (final a in [
        '10.0.0.5', 'http://10.1.2.3:8080/get.php', '172.16.0.1', '172.31.255.1', 'http://192.168.1.50', '100.64.0.1', '100.127.255.1', '169.254.1.1',
        'tuner.local', 'http://media.internal/list.m3u', 'iptv.lan:8080', 'box.home.arpa', 'http://tv.tail1234.ts.net/x', 'myserver:8080', 'http://[fd00::1]:80/', 'http://[fe80::1]/',
      ]) {
        expect(looksPrivateAddress(a), isTrue, reason: a);
      }
    });

    test('public addresses, this device and files are not', () {
      for (final a in [
        null, '', 'fixture.test', 'http://fixture.test:8080', '8.8.8.8', '172.15.0.1', '172.32.0.1', '100.63.0.1', '100.128.0.1', '192.169.1.1', 'http://example.com/list.m3u', 'local.example.com',
        'localhost:8080', '127.0.0.1', 'http://[2001:db8::1]/', r'C:\lists\tv.m3u', '/home/me/tv.m3u', 'rtmp://10.0.0.1/live',
      ]) {
        expect(looksPrivateAddress(a), isFalse, reason: '$a');
      }
    });

    test('a private address that does not answer says so, and a public one keeps its words', () async {
      final down = MockClient((r) async => throw http.ClientException('Connection refused', r.url));
      final private = await checkAccount('http://10.8.0.2:8080', 'u', 'p', client: down);
      expect(private.message, privateAddressHelp);
      expect(private.message, isNot(contains('10.8')));
      expect((await checkPlaylist('http://box.internal/a.m3u', client: down)).message, privateAddressHelp);
      expect((await checkPortal('http://10.8.0.2', _mac, client: down)).message, privateAddressHelp);
      expect((await checkTuner('192.168.1.50', client: down)).message, privateAddressHelp);
      expect((await checkGuide('http://box.lan/g.xml', client: down)).message, privateAddressHelp);

      expect((await checkAccount('http://fixture.test', 'u', 'p', client: down)).message, anyOf(contains('could not reach'), contains('turned the connection away')));
      expect((await checkPlaylist('http://fixture.test/a.m3u', client: down)).message, anyOf(contains('could not reach'), contains('turned the connection away')));
    });

    test('a private address that answers badly hears what actually went wrong', () async {
      final wrong = MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 0}}), 200));
      expect((await checkAccount('http://10.8.0.2', 'u', 'p', client: wrong)).message, wrongLogin);
      final page = MockClient((_) async => http.Response('<html></html>', 200));
      expect((await checkPlaylist('http://10.8.0.2/a.m3u', client: page)).message, contains('web page'));
    });

    test('a private address that answers just works', () async {
      final ok = MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}), 200));
      expect((await checkAccount('http://192.168.1.5', 'u', 'p', client: ok)).ok, isTrue);
    });

    test('a saved source that stops answering gets the same words', () {
      expect(reachText('SocketException', 'http://10.8.0.2'), privateAddressHelp);
      expect(plainErrorText(reachText('SocketException', 'http://10.8.0.2')), privateAddressHelp);
      expect(reachText('TimeoutException', 'box.local'), privateAddressHelp);
      expect(reachText('SocketException', 'http://fixture.test'), 'SocketException');
      expect(plainErrorText(reachText('SocketException', 'http://fixture.test')), contains('could not reach'));
      expect(reachText('The username or password is wrong.', 'http://10.8.0.2'), 'The username or password is wrong.');
      expect(reachText('HandshakeException', 'http://10.8.0.2'), 'HandshakeException');
    });

    test('playback explains it only when nothing answered', () {
      final none = explainFailure(internet: true, provider: const ProviderCheck(), privateAddress: true);
      expect(none.body, privateAddressHelp);
      expect(explainFailure(internet: false, provider: const ProviderCheck(), privateAddress: true).body, privateAddressHelp);
      expect(explainFailure(internet: true, provider: const ProviderCheck(answered: true, status: 403), privateAddress: true).title, 'The provider blocked this stream');
      expect(explainFailure(internet: true, provider: const ProviderCheck()).title, 'Your provider is not answering');
    });
  });

  group('typing a source in', () {
    test('a login needs all three fields and a real server', () {
      expect(loginGuess('', 'u', 'p').kind, GuessKind.unknown);
      expect(loginGuess('fixture.test', 'u', '').kind, GuessKind.unknown);
      final g = loginGuess('fixture.test:8080', ' u ', 'p');
      expect((g.kind, g.host, g.username, g.password), (GuessKind.account, 'http://fixture.test:8080', 'u', 'p'));
      expect(loginGuess('http://fixture.test:8080/panel', 'u', 'p').host, 'http://fixture.test:8080/panel');
      expect(loginGuess('hello there', 'u', 'p').kind, GuessKind.unknown);
    });

    test('a MAC address reads however it was typed, and is checked', () {
      expect(cleanMac('00:1a:79:ab:cd:ef'), _mac);
      expect(cleanMac('00-1A-79-AB-CD-EF'), _mac);
      expect(cleanMac('001A79ABCDEF'), _mac);
      expect(cleanMac('00:1A:79:AB:CD'), isNull);
      expect(cleanMac('zz:1A:79:AB:CD:EF'), isNull);
      expect(portalGuess('fixture.test/c/', 'nonsense').problem, contains('six pairs'));
      final g = portalGuess('fixture.test:8080/c/', '00-1a-79-ab-cd-ef');
      expect((g.kind, g.host, g.password), (GuessKind.portal, 'http://fixture.test:8080', _mac));
    });

    test('a portal address loses the page a browser shows', () {
      expect(portalBase('http://fixture.test/stalker_portal/c/'), 'http://fixture.test/stalker_portal');
      expect(portalBase('fixture.test:8080/c'), 'http://fixture.test:8080');
      expect(portalBase('http://fixture.test/c/index.html'), 'http://fixture.test');
      expect(portalBase('http://fixture.test/portal.php'), 'http://fixture.test');
      expect(tunerBase('192.168.1.50/discover.json'), 'http://192.168.1.50');
      expect(tunerBase('http://192.168.1.50:5004/'), 'http://192.168.1.50:5004');
    });

    test('pasting a portal address says where it belongs, instead of failing as a playlist', () {
      final g = guessSource('http://fixture.test/stalker_portal/c/');
      expect(g.kind, GuessKind.unknown);
      expect(g.problem, contains('MAC portal'));
      expect(guessSource('http://fixture.test/live/list.m3u').kind, GuessKind.playlist);
    });

    test('a guide link with a login is refused, and files and links pass', () {
      expect(guideProblem('http://fixture.test/xmltv.php?username=a&password=b'), contains('login'));
      expect(guideProblem('http://fixture.test/guide.xml.gz'), isNull);
      expect(guideProblem(r'C:\guides\tv.xml'), isNull);
      expect(guideProblem('hello there'), isNotNull);
      expect(guideTarget('fixture.test/guide.xml'), 'http://fixture.test/guide.xml');
    });

    test('only a command with no token in it may be kept', () {
      expect(keepableCommand('ffmpeg http://localhost/ch/12_', _mac), 'ffmpeg http://localhost/ch/12_');
      expect(keepableCommand('ffmpeg http://real.fixture.test/ch/12', _mac), isNull);
      expect(keepableCommand('ffmpeg http://localhost/ch/12?token=abc', _mac), isNull);
      expect(keepableCommand('ffmpeg http://localhost/$_mac/12', _mac), isNull);
      expect(bareLink('ffmpeg http://x.fixture.test/1?t=2'), 'http://x.fixture.test/1?t=2');
      expect(bareLink('nothing'), isNull);
    });
  });

  group('a guide link or file', () {
    http.Client answer(String body, [int code = 200]) => MockClient((_) async => http.Response(body, code));

    test('must look like a guide', () async {
      expect((await checkGuide('http://fixture.test/g.xml', client: answer('<tv></tv>'))).ok, isTrue);
      expect((await checkGuide('http://fixture.test/g', client: MockClient((_) async => http.Response.bytes([0x1f, 0x8b, 8, 0], 200)))).ok, isTrue);
      expect((await checkGuide('http://fixture.test/g', client: answer('<html>hi</html>'))).message, contains('web page'));
      expect((await checkGuide('http://fixture.test/g', client: answer('', 404))).message, contains('Nothing was found'));
    });
  });

  group('with a store', () {
    late Directory dir;
    late Store s;
    late _Fake fake;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('vsrc');
      s = quietStore(p.join(dir.path, 'a.db'), dir.path);
      fake = await _Fake.start();
    });

    tearDown(() async {
      await fake.stop();
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    int newest() => s.sql('SELECT max(id) AS id FROM source').first['id'] as int;

    group('portal', () {
      setUp(() => fake.routes = {'/portal.php': _portal()});

      test('passes its check and reads the expiry', () async {
        final c = await checkPortal(fake.base, _mac);
        expect(c.ok, isTrue);
        expect(DateTime.fromMillisecondsSinceEpoch(c.expiresAt! * 1000).year, anyOf(2031));
      });

      test('explains a refused MAC address, a block and a wrong address', () async {
        expect((await checkPortal(fake.base, '00:00:00:00:00:01')).message, portalRefused);
        fake.routes = {'/portal.php': _portal(status: 1)};
        expect((await checkPortal(fake.base, _mac)).message, portalBlocked);
        fake.routes = {};
        expect((await checkPortal(fake.base, _mac)).message, portalNotFound);
      });

      test('finds the door a Stalker install uses', () async {
        fake.routes = {'/stalker_portal/server/load.php': _portal()};
        expect((await checkPortal('${fake.base}/stalker_portal/c/', _mac)).ok, isTrue);
        expect(fake.seen.first, '/stalker_portal/portal.php');
      });

      test('imports live channels with groups, and keeps the MAC address out of the database', () async {
        final g = portalGuess(fake.base, _mac);
        expect(await s.addChecked(g, await checkGuess(g)), isNull);
        final id = newest();
        final src = s.sourceRow(id)!;
        expect(src['type'], 'portal');
        expect(src['username'], isNull);
        expect(await const FlutterSecureStorage().read(key: 'source-$id'), _mac);
        final rows = s.sql("SELECT id, title, number, guide_id, remote_id, ext, url, logo FROM item WHERE kind = 'live' ORDER BY number");
        expect(rows.map((r) => r['title']), ['Alpha One', 'Beta Sport']);
        expect(rows.first['guide_id'], 'alpha.one');
        expect(rows.first['logo'], '${fake.base}/misc/a.png');
        expect(rows.first['ext'], 'ffmpeg http://localhost/ch/11_');
        expect(rows.every((r) => r['url'] == null), isTrue, reason: 'stream links are never stored');
        expect(s.sql("SELECT name FROM category WHERE kind = 'live' ORDER BY pos").map((r) => r['name']), ['News', 'Sports']);
        final all = File(s.dbPath).readAsBytesSync();
        expect(latin1.decode(all).contains(_mac), isFalse);
        expect(s.sourceRow(id)!['last_error'], isNull);
      });

      test('makes the stream link at play time, with token and cookie, and stores none of it', () async {
        await s.addPortal(fake.base, _mac);
        final id = s.sql('SELECT id FROM item ORDER BY number').first['id'] as String;
        fake.hits.clear();
        final pl = await s.playChannel(id);
        expect(pl?.url, 'http://stream.fixture.test/live/11?play_token=abc');
        final link = fake.hits.where((r) => r.uri.queryParameters['action'] == 'create_link').single;
        expect(link.headers.value('authorization'), 'Bearer $_token');
        expect(link.headers.value('cookie'), contains('mac=$_mac'));
        expect(s.sql("SELECT 1 FROM item WHERE url LIKE '%play_token%' OR ext LIKE '%play_token%'"), isEmpty);
      });

      test('a command holding a token is never stored, and is fetched in memory at play time', () async {
        fake.routes = {'/portal.php': _portal(cmd: (id) => 'ffmpeg http://real.fixture.test/ch/$id?tok=SECRETTOKEN')};
        await s.addPortal(fake.base, _mac);
        expect(s.sql("SELECT 1 FROM item WHERE ext IS NOT NULL OR url IS NOT NULL"), isEmpty);
        expect(latin1.decode(File(s.dbPath).readAsBytesSync()).contains('SECRETTOKEN'), isFalse);
        final id = s.sql('SELECT id FROM item ORDER BY number').first['id'] as String;
        expect((await s.playChannel(id))?.url, 'http://stream.fixture.test/live/11?play_token=abc');
      });

      test('signs in again when a token has run out', () async {
        await s.addPortal(fake.base, _mac);
        final id = s.sql('SELECT id FROM item ORDER BY number').first['id'] as String;
        await s.playChannel(id);
        var dropped = false;
        final real = _portal();
        fake.routes = {
          '/portal.php': (HttpRequest r) {
            if (r.uri.queryParameters['action'] == 'create_link' && !dropped) {
              dropped = true;
              return 'Authorization failed.';
            }
            return real(r);
          },
        };
        expect((await s.playChannel(id))?.url, contains('play_token'));
        expect(dropped, isTrue);
      });

      test('a portal that stops answering gives no link, and a private one says why', () async {
        await s.addPortal(fake.base, _mac);
        final id = s.sql('SELECT id FROM item ORDER BY number').first['id'] as String;
        final sid = newest();
        await fake.stop();
        s.dropPortalSession(sid);
        expect(await s.playChannel(id), isNull);
        expect(s.cannotOpen(id).title, 'This title cannot be opened');
        s.db.execute("UPDATE source SET host = 'http://10.8.0.2' WHERE id = ?", [sid]);
        expect(s.cannotOpen(id).body, privateAddressHelp);
      });

      test('the connection check and a refresh work on a saved portal', () async {
        await s.addPortal(fake.base, _mac);
        final id = newest();
        expect((await s.checkSource(id, password: _mac)).ok, isTrue);
        fake.routes = {'/portal.php': _portal(refuse: true)};
        expect(await s.refresh(id), portalRefused);
        expect(plainErrorText(s.sourceRow(id)!['last_error'] as String), portalRefused);
      });

      test('the same MAC on the same portal is the same source, and another MAC is not', () async {
        await s.addPortal(fake.base, _mac);
        expect(await s.sameSourceNow(portalGuess(fake.base, _mac)), newest());
        expect(await s.sameSourceNow(portalGuess(fake.base, '00:1A:79:00:00:01')), isNull);
      });
    });

    group('tuner', () {
      setUp(() => fake.routes = {
        '/discover.json': {'FriendlyName': 'Fixture Flex', 'ModelNumber': 'HDFX', 'DeviceID': 'ABC', 'TunerCount': 4, 'DeviceAuth': 'SECRETAUTH'},
        '/lineup.json': [
          {'GuideNumber': '5.1', 'GuideName': 'WAAA-HD', 'URL': 'http://localhost:1/auto/v5.1'},
          {'GuideNumber': '7', 'GuideName': 'WBBB', 'URL': 'http://localhost:1/auto/v7'},
          {'GuideNumber': '9', 'GuideName': 'Locked', 'DRM': 1, 'URL': 'http://localhost:1/auto/v9'},
        ],
      });

      test('reads its name, tuner count and channel count', () async {
        final c = await checkTuner(fake.base);
        expect(c.ok, isTrue);
        expect(c.name, 'Fixture Flex');
        expect(c.maxStreams, 4);
        expect(c.message, contains('2 channels'));
      });

      test('explains something that is not a tuner, and a tuner with nothing on it', () async {
        fake.routes = {'/discover.json': {'hello': 1}};
        expect((await checkTuner(fake.base)).message, tunerNotFound);
        fake.routes = {'/discover.json': '<html>', '/lineup.json': '[]'};
        expect((await checkTuner(fake.base)).message, tunerNotFound);
        fake.routes = {'/discover.json': {'DeviceID': 'A'}, '/lineup.json': <Object>[]};
        expect((await checkTuner(fake.base)).message, tunerEmpty);
      });

      test('imports the lineup as playable channels, and uses its tuners as the limit', () async {
        final g = tunerGuess(fake.base);
        expect(await s.addChecked(g, await checkGuess(g)), isNull);
        final src = s.sourceRow(newest())!;
        expect((src['type'], src['name'], src['stream_limit']), ('tuner', 'Fixture Flex', 4));
        final rows = s.sql("SELECT id, title, number FROM item WHERE kind = 'live' ORDER BY number");
        expect(rows, hasLength(2), reason: 'a copy protected channel is left out');
        expect(rows.last['number'], 7);
        expect((await s.playChannel(rows.first['id'] as String))?.url, 'http://localhost:1/auto/v5.1');
        expect(latin1.decode(File(s.dbPath).readAsBytesSync()).contains('SECRETAUTH'), isFalse);
      });

      test('adding it twice is caught', () async {
        await s.addTuner(fake.base, 'T');
        expect(s.sameSource(tunerGuess(fake.base)), newest());
      });
    });

    group('guides', () {
      const playlist = '#EXTM3U\n#EXTINF:-1 tvg-id="alpha.one" group-title="News",Alpha One\nhttp://fixture.test/1.ts\n';

      test('old guide links move to their own table, and the column goes', () {
        final path = p.join(dir.path, 'old.db');
        final db = openDb(path);
        db.execute('PRAGMA user_version = 7');
        db.execute('ALTER TABLE source ADD COLUMN guide_url TEXT');
        for (final c in ['color', 'icon', 'guide_own', 'guide_hours', 'guide_shift_min', 'guide_at', 'guide_count', 'guide_error']) {
          db.execute('ALTER TABLE source DROP COLUMN $c');
        }
        db.execute('ALTER TABLE item DROP COLUMN no_guide');
        db.execute('DROP TABLE source_guide');
        db.execute("INSERT INTO source (id, name, type, guide_url) VALUES (1, 'A', 'm3u', 'http://fixture.test/g.xml'), (2, 'B', 'm3u', NULL)");
        db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'live', 'Radio stations')");
        db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('a', 1, 'live', 1, 'Rock', 'Rock', 0), ('b', 1, 'live', NULL, 'Big PPV', 'Big PPV', 0), ('c', 1, 'live', NULL, 'News', 'News', 0)");
        db.close();
        final again = openDb(path);
        expect(q(again, 'SELECT source_id, url FROM source_guide'), [{'source_id': 1, 'url': 'http://fixture.test/g.xml'}]);
        expect(again.select('PRAGMA table_info(source)').any((r) => r['name'] == 'guide_url'), isFalse);
        expect(q(again, 'SELECT id FROM item WHERE no_guide = 1 ORDER BY id').map((r) => r['id']), ['a', 'b']);
        expect(again.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(8));
        again.close();
      });

      test('series that fail leave channels, movies and the guide in place', () async {
        fake.routes = {
          '/player_api.php': (HttpRequest r) => switch (r.uri.queryParameters['action']) {
            null => jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}),
            'get_live_streams' => jsonEncode([{'stream_id': 1, 'name': 'One', 'category_id': '1', 'epg_channel_id': 'own.one'}]),
            'get_vod_streams' => jsonEncode([{'stream_id': 2, 'name': 'A Film (2020)', 'category_id': '1'}]),
            'get_series' => '<html>busy</html>',
            _ => '[]',
          },
          '/xmltv.php': _guideXml('own.one', 'Own One'),
        };
        final g = loginGuess(fake.base, 'viewer', 'fixture-p4ss');
        final trouble = await s.addChecked(g, await checkGuess(g));
        expect(trouble, startsWith('Series did not finish loading.'));
        expect(trouble, contains('web page'));
        final id = newest();
        final row = s.sourceRow(id)!;
        expect(row['synced_at'], isNotNull, reason: 'channels and movies did load');
        expect(plainErrorText(row['last_error'] as String), row['last_error']);
        expect(s.sourceCounts(id)['live'], 1);
        expect(s.sourceCounts(id)['movie'], 1);
        expect(row['guide_at'], isNotNull);
        expect(s.sql('SELECT count(*) AS n FROM listing').first['n'], greaterThan(0));
      });

      test('a refresh fills in a stream limit, and never replaces one set by hand', () async {
        fake.routes = {
          '/player_api.php': (HttpRequest r) => switch (r.uri.queryParameters['action']) {
            null => jsonEncode({'user_info': {'auth': 1, 'status': 'Active', 'max_connections': '3'}}),
            'get_live_streams' => jsonEncode([{'stream_id': 1, 'name': 'One', 'category_id': '1'}]),
            _ => '[]',
          },
        };
        final g = loginGuess(fake.base, 'viewer', 'fixture-p4ss');
        await s.addChecked(g, await checkGuess(g));
        final id = newest();
        s.setStreamLimit(id, null);
        await s.refresh(id);
        expect(s.streamLimit(id), 3);
        s.setStreamLimit(id, 1);
        await s.refresh(id);
        expect(s.streamLimit(id), 1);
      });

      test('a list that fails beside the others gets a second go by itself', () async {
        var tries = 0;
        fake.routes = {
          '/player_api.php': (HttpRequest r) => switch (r.uri.queryParameters['action']) {
            null => jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}),
            'get_live_streams' => jsonEncode([{'stream_id': 1, 'name': 'One', 'category_id': '1'}]),
            'get_series' => ++tries == 1 ? '<html>busy</html>' : jsonEncode([{'series_id': 5, 'name': 'A Show', 'category_id': '1'}]),
            _ => '[]',
          },
          '/xmltv.php': _guideXml('own.one', 'Own One'),
        };
        final g = loginGuess(fake.base, 'viewer', 'fixture-p4ss');
        expect(await s.addChecked(g, await checkGuess(g)), isNull);
        expect(tries, 2);
        final id = newest();
        expect(s.sourceRow(id)!['last_error'], isNull);
        expect(s.sourceCounts(id)['series'], 1);
      });

      test('rows are marked as they land, so nothing has to go back over them', () async {
        fake.routes = {
          '/player_api.php': (HttpRequest r) => switch (r.uri.queryParameters['action']) {
            null => jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}),
            'get_live_categories' => jsonEncode([{'category_id': '1', 'category_name': 'Radio'}, {'category_id': '2', 'category_name': 'News'}, {'category_id': '3', 'category_name': 'Adult'}]),
            'get_live_streams' => jsonEncode([
              {'stream_id': 1, 'name': 'Smooth FM', 'category_id': '1'},
              {'stream_id': 2, 'name': 'World News', 'category_id': '2', 'tv_archive': 1, 'tv_archive_duration': 3},
              {'stream_id': 3, 'name': 'Late XXX', 'category_id': '2'},
              {'stream_id': 4, 'name': 'Something', 'category_id': '3'},
            ]),
            'get_vod_streams' => jsonEncode([{'stream_id': 9, 'name': 'Red Light Stories (2019)', 'category_id': '1'}]),
            _ => '[]',
          },
        };
        final g = loginGuess(fake.base, 'viewer', 'fixture-p4ss');
        await s.addChecked(g, await checkGuess(g));
        final id = newest();
        final row = {for (final r in s.sql('SELECT remote_id, kind, adult, no_guide, catchup_days FROM item WHERE source_id = ?', [id])) '${r['kind']}${r['remote_id']}': r};
        expect(row['live1']!['no_guide'], 1);
        expect(row['live2']!['no_guide'], 0);
        expect(row['live2']!['adult'], 0);
        expect(row['live2']!['catchup_days'], 3);
        expect(row['live3']!['adult'], 1);
        expect(row['movie9']!['adult'], 1);
        expect(s.sql("SELECT adult FROM category WHERE source_id = ? AND name = 'Adult'", [id]).single['adult'], 1);
      });

      test('an account can carry extra guides from the moment it is added', () async {
        fake.routes = {
          '/player_api.php': (HttpRequest r) => r.uri.queryParameters['action'] == null ? jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}) : '[]',
          '/xmltv.php': _guideXml('own.one', 'Own One'),
          '/extra.xml': _guideXml('extra.one', 'Extra One', programmes: 3),
        };
        final g = loginGuess(fake.base, 'viewer', 'fixture-p4ss');
        expect(await s.addChecked(g, await checkGuess(g), guides: ['${fake.base}/extra.xml']), isNull);
        final id = newest();
        expect(s.sql('SELECT DISTINCT guide_id FROM listing ORDER BY 1').map((r) => r['guide_id']), ['extra.one', 'own.one']);
        expect(s.guideLinks(id).single['programmes'], 3);
        final r = s.sourceRow(id)!;
        expect(r['guide_count'], 2, reason: 'the guide the account names is counted apart');
        expect(r['guide_at'], isNotNull);
        final bytes = latin1.decode(File(s.dbPath).readAsBytesSync());
        expect(bytes.contains('fixture-p4ss'), isFalse, reason: 'the provider guide link holds the password and is never saved');
      });

      test('a plain and a gzipped guide both load, and a bad one is noted without stopping the rest', () async {
        final gz = File(p.join(dir.path, 'g.xml.gz'))..writeAsBytesSync(gzip.encode(utf8.encode(_guideXml('zip.one', 'Zip One'))));
        fake.routes = {'/p.m3u': playlist, '/g.xml': _guideXml('alpha.one', 'Alpha One'), '/dead.xml': 500};
        await s.addPlaylist('${fake.base}/p.m3u', guides: ['${fake.base}/dead.xml', gz.path, '${fake.base}/g.xml']);
        final rows = s.guideLinks(newest());
        expect(rows[0]['last_error'], replyProblem(500, login: false));
        expect(rows[0]['programmes'], isNull);
        expect((rows[1]['programmes'], rows[2]['programmes']), (2, 2));
        expect(s.sourceRow(newest())!['last_error'], isNull);
        expect(s.sql('SELECT DISTINCT guide_id FROM listing ORDER BY 1').map((r) => r['guide_id']), ['alpha.one', 'zip.one']);
      });

      test('a guide link that does not answer is noted in plain words', () async {
        fake.routes = {'/p.m3u': playlist};
        await s.addPlaylist('${fake.base}/p.m3u', guides: ['http://127.0.0.1:1/g.xml']);
        expect(s.guideLinks(newest()).single['last_error'], anyOf(contains('could not reach'), contains('turned the connection away')));
      });

      test('turning off the guide a source names stops it being fetched', () async {
        fake.routes = {'/p.m3u': '#EXTM3U url-tvg="${fake.base}/own.xml"\n${playlist.substring(8)}', '/own.xml': _guideXml('alpha.one', 'Alpha One')};
        await s.addPlaylist('${fake.base}/p.m3u');
        final id = newest();
        expect(fake.seen.where((u) => u == '/own.xml'), hasLength(1));
        s.setGuideOwn(id, false);
        await s.refresh(id);
        expect(fake.seen.where((u) => u == '/own.xml'), hasLength(1), reason: 'switched off, so not fetched again');
        s.setGuideOwn(id, true);
        await s.refreshGuide(id);
        expect(fake.seen.where((u) => u == '/own.xml'), hasLength(2));
      });

      test('a guide refresh leaves channels alone, and takes the link from the playlist head', () async {
        fake.routes = {'/p.m3u': '#EXTM3U url-tvg="${fake.base}/own.xml"\n${playlist.substring(8)}', '/own.xml': _guideXml('alpha.one', 'Alpha One'), '/x.xml': _guideXml('x', 'X')};
        await s.addPlaylist('${fake.base}/p.m3u');
        final id = newest();
        final synced = s.sourceRow(id)!['synced_at'];
        s.db.execute('UPDATE source SET synced_at = 5 WHERE id = ?', [id]);
        s.db.execute('DELETE FROM main.listing');
        expect(await s.addGuide(id, '${fake.base}/x.xml'), isNull);
        expect(synced, isNotNull);
        expect(s.sourceRow(id)!['synced_at'], 5, reason: 'a guide refresh is not a channel refresh');
        expect(s.sql('SELECT DISTINCT guide_id FROM listing ORDER BY 1').map((r) => r['guide_id']), ['alpha.one', 'x']);
      });

      test('a guide can be changed and removed', () async {
        fake.routes = {'/p.m3u': playlist, '/a.xml': _guideXml('a', 'A'), '/b.xml': _guideXml('b', 'B', programmes: 3)};
        await s.addPlaylist('${fake.base}/p.m3u', guides: ['${fake.base}/a.xml']);
        final row = s.guideLinks(newest()).single;
        await s.changeGuide(row['id'] as int, '${fake.base}/b.xml');
        expect(s.guideLinks(newest()).single['url'], '${fake.base}/b.xml');
        expect(s.guideLinks(newest()).single['programmes'], 3);
        s.removeGuide(row['id'] as int);
        expect(s.guideLinks(newest()), isEmpty);
      });

      test('removing a source takes its guide links with it', () async {
        fake.routes = {'/p.m3u': playlist, '/a.xml': _guideXml('a', 'A')};
        await s.addPlaylist('${fake.base}/p.m3u', guides: ['${fake.base}/a.xml']);
        await s.forgetSource(newest());
        expect(s.sql('SELECT * FROM source_guide'), isEmpty);
      });

      test('a guide interval reloads the guide alone, and off means it waits', () async {
        fake.routes = {'/p.m3u': '#EXTM3U url-tvg="${fake.base}/own.xml"\n${playlist.substring(8)}', '/own.xml': _guideXml('alpha.one', 'Alpha One')};
        await s.addPlaylist('${fake.base}/p.m3u');
        final id = newest();
        fake.seen.clear();
        // Channels are fresh and the guide is a day old, with no interval of its own.
        s.db.execute('UPDATE source SET guide_at = ?, synced_at = ?, refresh_hours = 12 WHERE id = ?', [nowS() - 86400, nowS(), id]);
        await s.refreshDue();
        expect(fake.seen, isEmpty);
        s.setGuideHours(id, 8);
        await s.refreshDue();
        expect(fake.seen.where((u) => u == '/own.xml'), hasLength(1));
        expect(s.sql("SELECT synced_at FROM source WHERE id = $id").first['synced_at'], greaterThan(nowS() - 60));
        expect(s.sourceRow(id)!['guide_at'], greaterThan(nowS() - 60));
        fake.seen.clear();
        await s.refreshDue();
        expect(fake.seen, isEmpty, reason: 'it just ran, so it waits the full interval');
      });

    });

    group('editing a source', () {
      const fakePass = 'fixture-new-p4ss';
      Object api() => (HttpRequest r) => switch (r.uri.queryParameters['action']) {
        null => jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}),
        'get_live_streams' => jsonEncode([{'stream_id': 9, 'name': 'Alpha One', 'num': 1, 'category_id': '1'}]),
        'get_live_categories' => jsonEncode([{'category_id': '1', 'category_name': 'News'}]),
        _ => '[]',
      };

      test('a new server and password keep channels and stars, and the password goes to the keystore', () async {
        fake.routes = {'/player_api.php': api()};
        final other = await _Fake.start();
        addTearDown(other.stop);
        other.routes = {'/player_api.php': api()};
        await s.addXtream(fake.base, 'viewer', 'fixture-old-p4ss');
        final id = newest();
        final channel = s.sql("SELECT id FROM item WHERE kind = 'live'").single['id'] as String;
        s.toggleStar(channel);
        await fake.stop();

        final g = loginGuess(other.base, 'viewer', fakePass);
        final c = await checkGuess(g);
        expect(c.ok, isTrue);
        expect(await s.changeSignIn(id, g, c), isNull);

        final r = s.sourceRow(id)!;
        expect((r['host'], r['username']), (other.base, 'viewer'));
        expect(s.sql("SELECT id FROM item WHERE kind = 'live'").single['id'], channel);
        expect(s.sql('SELECT 1 FROM star WHERE item_id = ?', [channel]), hasLength(1));
        expect(await const FlutterSecureStorage().read(key: 'source-$id'), fakePass);
        expect((await s.playChannel(channel))?.url, contains('/live/viewer/$fakePass/'));
        expect(latin1.decode(File(s.dbPath).readAsBytesSync()).contains(fakePass), isFalse);
      });

      test('a blank password means keep the one saved', () async {
        fake.routes = {'/player_api.php': api()};
        await s.addXtream(fake.base, 'viewer', 'fixture-old-p4ss');
        final id = newest();
        final g = await s.withSavedSecret(id, SourceGuess(GuessKind.account, host: fake.base, username: 'someone', password: ''));
        expect(g.password, 'fixture-old-p4ss');
        expect(await s.changeSignIn(id, g, await checkGuess(g)), isNull);
        expect(s.sourceRow(id)!['username'], 'someone');
      });

      test('the form never reads a saved password back', () async {
        fake.routes = {'/player_api.php': api()};
        await s.addXtream(fake.base, 'viewer', 'fixture-old-p4ss');
        final g = s.currentSignIn(s.sourceRow(newest())!);
        expect((g.host, g.username, g.password), (fake.base, 'viewer', null));
      });

      test('another source already at that address is caught, but the same one is not', () async {
        fake.routes = {'/player_api.php': api()};
        await s.addXtream(fake.base, 'viewer', 'p');
        final id = newest();
        final g = loginGuess(fake.base, 'viewer', 'p');
        expect(s.sameSource(g), id);
        expect(s.sameSource(g, except: id), isNull);
      });

      test('a name, color and icon are saved, and a blank name changes nothing', () {
        s.db.execute("INSERT INTO source (id, name, type) VALUES (9, 'A', 'm3u')");
        s.setSourceLook(9, name: 'Family', color: 'Teal', icon: 'antenna');
        s.setSourceLook(9, name: '  ', color: 'Pink');
        final r = s.sourceRow(9)!;
        expect((r['name'], r['color'], r['icon']), ('Family', 'Pink', null));
        expect(s.sourceColors(), {9: 'Pink'});
      });
    });

    test('a saved source that stops answering keeps the plain words, or the private note', () async {
      // Nothing listens on port 1. Loopback reads as public, so the words stay as they were.
      s.db.execute("INSERT INTO source (id, name, type, url) VALUES (3, 'A', 'm3u', 'http://localhost:1/a.m3u')");
      expect(plainErrorText(await s.refresh(3)), anyOf(contains('could not reach'), contains('turned the connection away')));
      // 192.0.2.1 style test nets would wait on a timeout, so the wording step is checked directly.
      expect(reachText('ClientException', 'http://192.168.1.9/a.m3u'), privateAddressHelp);
    });

    test('a next refresh time reads plainly', () {
      final now = nowS();
      expect(nextRefreshAt({'refresh_hours': 12, 'synced_at': now}), now + 12 * 3600);
      expect(nextRefreshAt({'refresh_hours': 0, 'synced_at': now}), isNull);
      expect(nextGuideAt({'guide_hours': 0}), isNull);
      expect(nextGuideAt({'guide_hours': 8, 'guide_at': now}), now + 8 * 3600);
      expect(untilText(now + 5), 'soon');
      expect(untilText(now + 3 * 3600 + 120), matches(r'^in [23] hr \d+ min$'));
      expect(untilText(now + 5 * 86400 + 10), 'in 5 days');
      expect(manyText(57178), '57,178');
      expect(manyText(999), '999');
      expect(manyText(1234567), '1,234,567');
    });
  });

  test('a portal import reports only fixed words on failure', () {
    expect(safeImportError(const SourceFailure(portalRefused)), portalRefused);
    expect(plainError(const SourceFailure(tunerEmpty)), tunerEmpty);
  });

  test('a failed portal request never quotes the MAC address', () async {
    late http.BaseRequest got;
    final c = PortalClient(address: 'http://fixture.test', mac: _mac, client: MockClient((r) async {
      got = r;
      throw http.ClientException('Connection refused', r.url);
    }));
    final out = await c.signIn().then((_) => '', onError: (Object e) => '$e');
    expect(out, isNot(contains(_mac)));
    expect(got.url.toString(), isNot(contains(_mac)));
    expect(got.headers['Cookie'], contains(_mac));
  });

  test('a tuner address is only ever the one typed', () async {
    final seen = <String>{};
    final c = TunerClient(address: '192.168.1.50', client: MockClient((r) async {
      seen.add(r.url.host);
      return http.Response(jsonEncode({'DeviceID': 'A', 'BaseURL': 'http://10.0.0.9'}), 200);
    }));
    await c.discover();
    expect(seen, {'192.168.1.50'});
  });

}

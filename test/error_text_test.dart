import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/importer.dart' show safeImportError;
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/sources/xtream_client.dart';

void main() {
  test('a video output that will not start is told apart from a stream problem', () {
    expect(isNoVideoOutput('Error opening/initializing the VO window.'), isTrue);
    expect(isNoVideoOutput('Error opening/initializing the selected video_out (--vo) device.'), isTrue);
    expect(isNoVideoOutput('Failed to open the stream'), isFalse);
    expect(noVideoOutputText, contains('Video decoding'));
  });

  Future<String> login(int status, {String body = '', Map<String, String> headers = const {}}) async =>
      (await checkAccount('http://fixture.test', 'viewer', 'hunter2', client: MockClient((_) async => http.Response(body, status, headers: headers)))).message;

  group('a login that fails says why', () {
    test('a 403 is about the connection, not the password, and names a VPN', () async {
      final text = await login(403);
      expect(text, contains('blocked this connection'));
      expect(text, contains('error 403'));
      expect(text, contains('VPN'));
      expect(text, isNot(contains('username or password')));
    });

    test('a firewall in front of the server is named', () async {
      expect(await login(403, headers: {'cf-ray': 'abc'}), contains('firewall'));
      expect(await login(403, headers: {'server': 'cloudflare'}), contains('firewall'));
    });

    test('a reply that gives its reason is believed, and never quoted', () async {
      expect(await login(403, body: 'Access from VPN networks is denied'), vpnBlocked);
      expect(await login(403, body: 'Your country is not allowed'), regionBlocked);
      expect(await login(403, body: 'ISP blocked'), ispBlocked);
      expect(await login(403, body: 'Your IP has been banned'), addressBlocked);
      expect(await login(403, body: 'blocked user agent'), agentBlocked);
      expect(await login(403, body: 'Line expired'), accountExpired);
      expect(await login(403, body: 'Max connections reached'), tooManyOpen);
      expect(await login(403, body: 'secret-looking words'), isNot(contains('secret-looking')));
    });

    test('each status reads differently', () async {
      expect(await login(401), wrongLogin);
      expect(await login(402), contains('payment'));
      expect(await login(404), contains('Nothing answers'));
      expect(await login(407), contains('proxy'));
      expect(await login(429), contains('too many tries'));
      expect(await login(451), contains('your country'));
      expect(await login(458), contains('too many connections'));
      expect(await login(500), contains('internal error'));
      expect(await login(503), contains('down or overloaded'));
      expect(await login(521), contains('down or overloaded'));
      expect(await login(522), contains('too long'));
      expect(await login(526), contains('secure connection'));
      expect(await login(599), contains('error 599'));
    });

    test('what the account says about itself', () async {
      String account(Map<String, Object?> user) => jsonEncode({'user_info': user});
      expect(await login(200, body: account({'auth': 0})), wrongLogin);
      expect(await login(200, body: account({'auth': 0, 'status': 'Expired'})), accountExpired);
      expect(await login(200, body: account({'auth': 0, 'status': 'Banned'})), accountBanned);
      expect(await login(200, body: account({'auth': 1, 'status': 'Banned'})), accountBanned);
      expect(await login(200, body: account({'auth': 1, 'status': 'Disabled'})), accountOff);
      expect(await login(200, body: account({'auth': 1, 'status': 'Paused'})), contains('paused'));
    });

    test('a page or the wrong kind of reply is called what it is', () async {
      expect(await login(200, body: '<html><body>Welcome</body></html>'), webPage);
      expect(await login(200, body: '<html>Blocked: VPN detected</html>'), vpnBlocked);
      expect(await login(200, body: 'hello there'), notIptv);
      expect(await login(200, body: '{"server_info": {}}'), notAccount);
    });
  });

  group('network failures say why', () {
    test('each kind reads differently', () {
      expect(plainError(const SocketException('Failed host lookup')), notFoundText);
      expect(plainError(http.ClientException('Connection refused, errno = 10061')), portClosedText);
      expect(plainError(http.ClientException('The remote computer refused the network connection')), portClosedText);
      expect(plainError(const SocketException('Connection reset by peer')), cutOffText);
      expect(plainError(const SocketException('Network is unreachable')), noRouteText);
      expect(plainError(const SocketException('The semaphore timeout period has expired')), tooLongText);
      expect(plainError(const HandshakeException('bad')), secureText);
    });

    test('a private address that cannot be reached asks for that network', () {
      expect(plainError(const SocketException('Failed host lookup'), address: 'http://10.8.0.2'), privateAddressHelp);
      expect(plainError(const SocketException('Network is unreachable'), address: 'http://10.8.0.2'), privateAddressHelp);
    });

    test('a failed name lookup on a public address still mentions a VPN', () {
      expect(notFoundText, contains('VPN'));
      expect(tooLongText, contains('VPN'));
    });
  });

  group('links and saved errors', () {
    Future<String> link(int status) async => (await checkPlaylist('http://fixture.test/a.m3u', client: MockClient((_) async => http.Response('', status)))).message;

    test('a link has its own wording', () async {
      expect(await link(401), contains('refused this link'));
      expect(await link(403), contains('blocked this connection'));
      expect(await link(404), contains('Nothing was found'));
      expect(await link(503), contains('down or overloaded'));
    });

    test('everything Vesper words survives being saved and read back', () {
      for (final text in [replyProblem(403), replyProblem(403, headers: {'cf-ray': 'a'}), replyProblem(521), replyProblem(404, login: false), wrongLogin, vpnBlocked, accountStateText('paused'), notFoundText, portClosedText]) {
        expect(plainErrorText(text), text);
      }
    });

    test('an import error keeps its reason and never the link', () {
      const url = 'http://host/get.php?username=u&password=SECRET';
      final text = safeImportError(http.ClientException('Connection refused', Uri.parse(url)));
      expect(text, portClosedText);
      expect(text, isNot(contains('SECRET')));
      expect(plainErrorText(text), text);
    });

    test('a damaged reply word is never trusted as a saved message', () {
      expect(plainErrorText('http://host/?password=SECRET'), isNot(contains('SECRET')));
      expect(plainErrorText('error 403 http://host/?password=SECRET'), isNot(contains('SECRET')));
    });
  });

  group('a big list', () {
    http.StreamedResponse drip(http.BaseRequest r, List<int> gapsMs) {
      Stream<List<int>> out() async* {
        yield utf8.encode('[');
        for (final gap in gapsMs) {
          await Future<void>.delayed(Duration(milliseconds: gap));
          yield utf8.encode(' ');
        }
        yield utf8.encode(']');
      }

      return http.StreamedResponse(out(), 200, request: r);
    }

    XtreamClient client(List<int> gaps) => XtreamClient(
      base: 'http://fixture.test',
      user: 'u',
      password: 'p',
      firstByte: const Duration(milliseconds: 200),
      stall: const Duration(milliseconds: 120),
      client: MockClient.streaming((r, _) async => drip(r, gaps)),
    );

    test('finishes however long it takes while it keeps arriving', () async {
      expect(await client([60, 60, 60, 60, 60]).seriesList(), isEmpty);
    });

    test('gives up when it stops moving', () async {
      await expectLater(client([60, 400]).seriesList(), throwsA(isA<TimeoutException>()));
    });
  });

  test('a part that failed keeps its reason when saved', () {
    final text = partFailed('Series', tooLongText);
    expect(plainErrorText(text), text);
    expect(text, contains('Refresh now'));
    expect(plainErrorText('Series did not finish loading. Press Refresh now to try again. http://host/?password=SECRET'), isNot(contains('SECRET')));
  });
}

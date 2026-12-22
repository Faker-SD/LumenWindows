import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/art.dart';
import 'package:vesper/ui/net_image.dart';

// A one pixel PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
final _svg = utf8.encode('<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>');

/// A fake network. [answer] gives, for the nth ask, an error to throw or a status and body.
class _Net extends HttpOverrides {
  _Net(this.answer);
  final Object Function(Uri url, int n) answer;
  final asked = <Uri>[];
  int? perSite;
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(this);
}

class _Client implements HttpClient {
  _Client(this.net);
  final _Net net;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  set maxConnectionsPerHost(int? n) => net.perSite = n;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    net.asked.add(url);
    final a = net.answer(url, net.asked.length);
    if (a is Exception) throw a;
    final (status, body) = a as (int, List<int>);
    return _Request(status, body);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Request implements HttpClientRequest {
  _Request(this.status, this.body);
  final int status;
  final List<int> body;
  @override
  Future<HttpClientResponse> close() async => _Response(status, body);
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, this.body);
  @override
  final int statusCode;
  final List<int> body;
  @override
  int get contentLength => body.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(body).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Lets the fake network answer and the engine decode what came back.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump();
  }
  await t.pump(const Duration(milliseconds: 300));
}

_Net _use(Object Function(Uri url, int n) answer) {
  final net = _Net(answer);
  HttpOverrides.global = net;
  addTearDown(() => HttpOverrides.global = null);
  return net;
}

Widget _page(Widget child, {Color color = Colors.black}) => MaterialApp(
  home: ColoredBox(color: color, child: Center(child: SizedBox.square(dimension: 40, child: child))),
);

void main() {
  testWidgets('a logo whose site has a lapsed certificate loads from the same address over http', (t) async {
    final net = _use((u, _) => u.scheme == 'https' ? const HandshakeException('certificate has expired') : (200, _png));
    await t.pumpWidget(_page(const NetImage('https://logos.example.test/one.png', failed: Text('L'))));
    await _settle(t);
    expect(net.asked.map((u) => u.scheme), ['https', 'http'], reason: 'tried once over https, then once over http');
    expect(find.text('L'), findsNothing);
  });

  testWidgets('pictures are fetched a few at a time to each site, not hundreds at once', (t) async {
    final net = _use((_, _) => (200, _png));
    await t.pumpWidget(_page(const NetImage('https://logos.example.test/cap.png', failed: Text('L'))));
    await _settle(t);
    expect(net.perSite, 6);
  });

  testWidgets('a crest whose connection failed is tried again, even when the page redraws meanwhile', (t) async {
    const url = 'https://a.example.test/crest.png';
    final net = _use((_, n) => n == 1 ? const SocketException('The semaphore timeout period has expired') : (200, _png));
    Widget crest() => Art(url, cache: 40, fit: BoxFit.contain, fallback: const Text('L'));
    await t.pumpWidget(_page(crest()));
    await _settle(t);
    expect(net.asked, hasLength(1));
    expect(find.text('L'), findsOneWidget, reason: 'initials while it failed');
    // Scores coming in redraw the page while the crest waits for its next try.
    await t.pumpWidget(_page(crest(), color: Colors.white));
    await t.pump(const Duration(seconds: 16));
    await _settle(t);
    expect(net.asked, hasLength(2), reason: 'asked again on its own');
    expect(find.text('L'), findsNothing, reason: 'and the crest shows');
  });

  testWidgets('an animation asked for still shows its first picture and stays there', (t) async {
    final gif = base64Decode('R0lGODlhAgACAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQABQAAACwAAAAAAgACAAAIBgABCAQQEAAh+QQBBQABACwAAAAAAgACAIEAAP8AAAAAAAAAAAAIBgABCAQQEAA7');
    _use((_, _) => (200, gif));
    await t.pumpWidget(_page(const NetImage('https://a.example.test/move.gif', still: true, failed: Text('L'))));
    await _settle(t);
    expect(find.text('L'), findsNothing, reason: 'its first picture shows');
    await t.pump(const Duration(seconds: 1));
    expect(t.hasRunningAnimations, isFalse, reason: 'and nothing moves on');
  });
  testWidgets('a site that has no such picture is not asked again and again', (t) async {
    const url = 'https://a.example.test/none.png';
    final net = _use((_, _) => (404, <int>[]));
    await t.pumpWidget(_page(const NetImage(url, failed: Text('L'))));
    await _settle(t);
    await t.pump(const Duration(minutes: 2));
    await _settle(t);
    expect(net.asked, hasLength(1));
    expect(find.text('L'), findsOneWidget);
    // Another tile with the same address, while it rests, shows initials without asking.
    await t.pumpWidget(_page(const NetImage(url, key: ValueKey(2), failed: Text('L'))));
    await _settle(t);
    expect(net.asked, hasLength(1));
    expect(find.text('L'), findsOneWidget);
  });

  testWidgets('an SVG logo, which cannot be drawn, shows the initials and is asked for once', (t) async {
    final net = _use((_, _) => (200, _svg));
    await t.pumpWidget(_page(const NetImage('https://logos.example.test/drawing.svg', failed: Text('L'))));
    await _settle(t);
    await t.pump(const Duration(minutes: 2));
    await _settle(t);
    expect(net.asked, hasLength(1));
    expect(find.text('L'), findsOneWidget);
  });

  testWidgets('a tile made while its address rests after a failed connection tries again once the rest is over', (t) async {
    const url = 'https://a.example.test/later.png';
    final net = _use((_, _) => (200, _png));
    artFailed(url);
    await t.pumpWidget(_page(const NetImage(url, failed: Text('L'))));
    await _settle(t);
    expect(net.asked, isEmpty, reason: 'not while it rests');
    expect(find.text('L'), findsOneWidget);
    await t.pump(const Duration(seconds: 46));
    await _settle(t);
    expect(net.asked, hasLength(1));
    expect(find.text('L'), findsNothing);
    expect(artUrl(url), url, reason: 'a picture that loaded no longer rests');
  });
}

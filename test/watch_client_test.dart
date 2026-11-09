import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/addon_client.dart';
import 'package:vesper/core/sources/failure.dart';

import 'watch_fixtures.dart';

const _base = 'https://a.example.test/abc';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('addonBase cleans what people paste', () {
    for (final pasted in [
      'stremio://a.example.test/abc/manifest.json',
      ' https://a.example.test/abc/manifest.json ',
      'https://a.example.test/abc/',
      'https://a.example.test/abc',
      'HTTPS://a.example.test/abc/manifest.json\n',
    ]) {
      expect(addonBase(pasted), _base, reason: pasted);
    }
    expect(addonBase('http://127.0.0.1:7171/manifest.json'), 'http://127.0.0.1:7171');
  });

  test('a link with settings after a question mark keeps them, after the path', () async {
    expect(addonBase('https://a.example.test/cfg/MANIFEST.JSON?x=1#top'), 'https://a.example.test/cfg?x=1');
    final asked = <String>[];
    final c = AddonClient('https://a.example.test/cfg?x=1', client: MockClient((r) async {
      asked.add(r.url.toString());
      return _json(fakeManifest);
    }));
    await c.manifest();
    expect(asked.single, 'https://a.example.test/cfg/manifest.json?x=1');
    expect(c.configureUrl, 'https://a.example.test/cfg/configure?x=1');
  });

  test('addonBase returns null for text that is not a link', () {
    for (final bad in ['hello', 'ftp://x/manifest.json', '', '   ', 'https://']) {
      expect(addonBase(bad), isNull, reason: bad);
    }
  });

  test('catalog builds the extras path', () async {
    final asked = <String>[];
    final c = AddonClient(_base, client: MockClient((r) async {
      asked.add(r.url.toString());
      return _json(fakeShows);
    }));
    final rows = await c.catalog('series', 'top', search: 'game of thrones', skip: 100);
    expect(rows.map((m) => m.name), ['Northbound', 'Low Tide']);
    await c.catalog('movie', 'top');
    await c.catalog('movie', 'top', genre: 'Drama');
    expect(asked, [
      '$_base/catalog/series/top/search=game%20of%20thrones&skip=100.json',
      '$_base/catalog/movie/top.json',
      '$_base/catalog/movie/top/genre=Drama.json',
    ]);
  });

  test('manifest and meta read their replies', () async {
    final c = AddonClient(_base, client: MockClient((r) async {
      if (r.url.path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (r.url.path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      return _json({'meta': null});
    }));
    expect((await c.manifest()).name, 'Test Meta');
    expect((await c.meta('series', 'tt9100001'))!.videos, hasLength(4));
    expect(await c.meta('movie', 'tt0'), isNull);
    expect(c.configureUrl, '$_base/configure');
  });

  Future<AddonProblem> problemOf(Future<void> Function() f) async {
    try {
      await f();
    } on AddonFailure catch (e) {
      return e.problem;
    }
    fail('no AddonFailure');
  }

  test('each way of failing has its own problem', () async {
    AddonClient answering(http.Response r) => AddonClient(_base, client: MockClient((_) async => r));
    expect(await problemOf(() => answering(http.Response('nope', 404)).manifest()), AddonProblem.notAddon);
    expect(await problemOf(() => answering(http.Response('<html>', 200)).manifest()), AddonProblem.notAddon);
    expect(await problemOf(() => answering(_json({'id': 'x'})).manifest()), AddonProblem.notAddon);
    expect(await problemOf(() => answering(http.Response('no', 401)).manifest()), AddonProblem.refused);
    expect(await problemOf(() => answering(http.Response('busy', 503)).catalog('movie', 'top')), AddonProblem.badReply);
    expect(await problemOf(() => answering(http.Response('{"metas": [', 200)).catalog('movie', 'top')), AddonProblem.badReply);
    final refused = AddonClient(_base, client: MockClient((_) => throw const SocketException('refused')));
    expect(await problemOf(refused.manifest), AddonProblem.unreachable);
    final slow = AddonClient(_base, wait: const Duration(milliseconds: 50), client: MockClient((_) => Completer<http.Response>().future));
    expect(await problemOf(slow.manifest), AddonProblem.timeout);
  });

  test('an addon that must be set up first says so', () async {
    final m = Map<String, Object?>.of(fakeStreamManifest)..['behaviorHints'] = {'configurable': true, 'configurationRequired': true};
    final c = AddonClient(_base, client: MockClient((_) async => _json(m)));
    expect(await problemOf(c.manifest), AddonProblem.needsSetup);
  });

  test('failure text never contains the address', () {
    for (final p in AddonProblem.values) {
      final text = addonFailure(p);
      expect(text, isNotEmpty);
      expect(text, isNot(contains('example.test')));
      expect(text, isNot(contains('abc')));
      expect(text, isNot(contains('—')));
      expect(AddonFailure(p).toString(), text);
    }
  });

  test('a big reply still reads', () async {
    final many = {
      'metas': [
        for (var i = 0; i < 3000; i++) {'id': 'tt$i', 'type': 'movie', 'name': 'Title $i', 'description': 'x' * 80},
      ],
    };
    final c = AddonClient(_base, client: MockClient((_) async => _json(many)));
    expect(await c.catalog('movie', 'top'), hasLength(3000));
  });
}

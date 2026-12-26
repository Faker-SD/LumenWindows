import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/source_race.dart';
import 'package:vesper/core/addons/streams.dart';

// The best stream plays when its server answers in time; a quicker one when it doesn't (the owner, 2026-12-22).
void main() {
  WatchStream s(String url) => parseStreams({'streams': [{'name': 'T', 'url': url}]}, addonId: 1, addonName: 'T').first;
  test('the best answers in time: it plays', () async {
    final c = MockClient((r) async => http.Response('', 206));
    final got = await raceStreams(s('https://a/1'), [s('https://b/2')], client: c);
    expect(got.url, 'https://a/1');
  });
  test('the best is slow: the one that answered plays', () async {
    final c = MockClient((r) async {
      if (r.url.host == 'a') await Future<void>.delayed(const Duration(seconds: 3));
      return http.Response('', 206);
    });
    final got = await raceStreams(s('https://a/1'), [s('https://b/2')], client: c, grace: const Duration(milliseconds: 200));
    expect(got.url, 'https://b/2');
  });
  test('none answers: the best still plays', () async {
    final c = MockClient((r) async => http.Response('', 404));
    final got = await raceStreams(s('https://a/1'), [s('https://b/2')], client: c, grace: const Duration(milliseconds: 100), most: const Duration(milliseconds: 300));
    expect(got.url, 'https://a/1');
  });

  test('by the order of the list, only the first addon\'s own may take its place', () {
    WatchStream of(String addon, String url) => parseStreams({'streams': [{'name': 'T', 'url': url}]}, addonId: 1, addonName: addon).first;
    final first = of('SELection', 'https://a/1'), its = of('SELection', 'https://a/2'), other = of('Other', 'https://b/1');
    expect(raceRivals(first, [other, first, its], ownOnly: true).map((x) => x.url), ['https://a/2']);
    expect(raceRivals(first, [other, first, its], ownOnly: false), hasLength(2));
  });
}

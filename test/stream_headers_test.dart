import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/stream_headers.dart';
import 'package:vesper/core/addons/streams.dart';

// What an addon says its stream's server must be told is sent, and a game that keeps ending gives way (the owner,
// 2026-12-27: Sports Streams stopped by itself on the PC, and played on the phone).
void main() {
  test('headers are kept by address, and a comma inside one is marked', () {
    const agent = 'Mozilla/5.0 (KHTML, like Gecko) Chrome';
    rememberHeaders(parseStreams({'streams': [
      {'name': 'a', 'url': 'https://a.test/1', 'behaviorHints': {'proxyHeaders': {'request': {'User-Agent': agent, 'Referer': 'https://b.test/'}}}},
      {'name': 'b', 'url': 'https://a.test/2'},
    ]}, addonId: 1, addonName: 'Sports Streams'));
    expect(headersFor('https://a.test/1'), {'User-Agent': agent, 'Referer': 'https://b.test/'});
    expect(headersFor('https://a.test/2'), isEmpty);
    expect(headerFields(headersFor('https://a.test/1')), r'User-Agent: Mozilla/5.0 (KHTML\, like Gecko) Chrome,Referer: https://b.test/');
    expect(headerFields({'X': 'a\r\nY: b'}), '', reason: 'no line of its own slipped in');
  });

  test('a game that ends plays again once; ending again soon, another takes its place', () {
    final t = DateTime(2026, 12, 27, 8);
    final e = ShortEnds()..began(t);
    expect(e.ended(t.add(const Duration(seconds: 24))), isFalse);
    expect(e.ended(t.add(const Duration(seconds: 50))), isTrue);
    expect(e.ended(t.add(const Duration(minutes: 40))), isFalse, reason: 'after playing long, it starts over');
    expect(e.ended(t.add(const Duration(minutes: 80))), isFalse);
  });
}

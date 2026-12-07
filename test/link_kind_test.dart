import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sources/link_kind.dart';

void main() {
  test('Details says HTTPS or HTTP, the server and the format, and nothing of the path or query', () {
    final line = linkKind('https://cdn.example.test/live/abc123/index.m3u8?token=secret');
    expect(line, 'HTTPS (encrypted) · cdn.example.test · HLS (.m3u8)');
    expect(line, isNot(contains('secret')));
    expect(line, isNot(contains('abc123')));
    expect(linkKind('http://10.0.0.5:8080/play/1.ts'), 'HTTP (not encrypted) · 10.0.0.5 · MPEG-TS (.ts)');
    expect(linkKind('nonsense'), 'Link: not a web address');
  });
}

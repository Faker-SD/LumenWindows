import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/subtitle_data.dart';
import 'package:vesper/core/popout_open.dart';
import 'package:vesper/core/popout_wire.dart';

// The messages between Vesper and its pop-out window (ADR 0017). The link is
// made up and holds no real key.

const _link = 'https://cdn.example.test/play/KEY123/film.mkv';

PopOpen _open() => const PopOpen(
  url: _link,
  headers: {'Referer': 'https://addon.example.test'},
  title: 'Northbound',
  line: 'S1 · E2',
  from: Duration(minutes: 12),
  art: 'https://images.example.test/bg.jpg',
  audio: PopTrack(lang: 'eng', label: 'Surround · eng'),
  addonSub: PopAddonSub(key: 'addon:1:9', url: 'https://subs.example.test/KEY123/9.srt', lang: 'eng'),
  subStyle: SubtitleStyle(color: 'Yellow', size: 40, position: 90),
  volume: 0,
  unmuted: 65,
  speed: 1.25,
  shape: 'crop',
  subDelay: Duration(milliseconds: -300),
  audioDelay: Duration(milliseconds: 200),
  night: true,
  props: {'cache': 'auto', 'deinterlace': 'no'},
  hwdec: 'auto-safe',
  output: 'gpu',
  buffer: 'large',
  place: [100, 200, 640, 360],
  main: 4242,
);

void main() {
  test('an open goes over the wire and comes back the same', () {
    final line = _open().toMsg().encode();
    expect(line.contains('\n'), isFalse, reason: 'one message, one line');
    final o = PopOpen.fromMsg(PopMsg.decode(line)!)!;
    expect(o.url, _link);
    expect(o.headers, {'Referer': 'https://addon.example.test'});
    expect(o.title, 'Northbound');
    expect(o.line, 'S1 · E2');
    expect(o.from, const Duration(minutes: 12));
    expect(o.audio?.lang, 'eng');
    expect(o.audio?.label, 'Surround · eng');
    expect(o.addonSub?.key, 'addon:1:9');
    expect(o.addonSub?.url, 'https://subs.example.test/KEY123/9.srt');
    expect(o.subStyle.color, 'Yellow');
    expect(o.subStyle.size, 40);
    expect(o.subStyle.position, 90);
    expect(o.subStyle.edge, SubtitleEdge.medium);
    expect(o.volume, 0);
    expect(o.unmuted, 65);
    expect(o.speed, 1.25);
    expect(o.shape, 'crop');
    expect(o.subDelay, const Duration(milliseconds: -300));
    expect(o.audioDelay, const Duration(milliseconds: 200));
    expect(o.night, isTrue);
    expect(o.props, {'cache': 'auto', 'deinterlace': 'no'});
    expect(o.hwdec, 'auto-safe');
    expect(o.output, 'gpu');
    expect(o.buffer, 'large');
    expect(o.place, [100, 200, 640, 360]);
    expect(o.main, 4242);
  });

  test('no message but an open can carry a link, a header or a subtitle file', () {
    final sneaky = {
      'url': _link,
      'headers': {'Cookie': 'KEY123'},
      'subUrl': 'https://subs.example.test/KEY123/9.srt',
      'art': 'https://x.test/a.jpg',
      'ms': 5,
    };
    for (final t in [PopTo.mute, PopTo.close, PopFrom.at, PopFrom.ended, PopFrom.expand, PopFrom.closed, PopFrom.failed, PopFrom.place, PopFrom.touched]) {
      final line = PopMsg(t, sneaky).encode();
      expect(line, isNot(contains('KEY123')), reason: '$t must not carry the key');
      expect(line, isNot(contains('example.test')), reason: '$t must not carry a link');
      final back = PopMsg.decode(line)!;
      expect(back.type, t);
      expect(back.data.keys.toSet().intersection(popLinkFields), isEmpty);
      expect(back.integer('ms'), 5, reason: 'everything else goes through');
    }
    expect(_open().toMsg().encode(), contains('KEY123'), reason: 'the open is the one message that does');
  });

  test('a place message says where playback is, and the volume', () {
    final m = PopMsg.decode(popPlace(PopFrom.at, at: const Duration(minutes: 3), length: const Duration(minutes: 50), playing: true, volume: 40).encode())!;
    expect(m.type, PopFrom.at);
    expect(m.integer('ms'), 180000);
    expect(m.integer('len'), 3000000);
    expect(m.flag('playing'), isTrue);
    expect(m.number('vol'), 40);
  });

  test('lines that are not messages are skipped, so the engine\'s own prints do no harm', () async {
    final lines = [
      'The Dart VM service is listening on http://127.0.0.1:1234/',
      '1280 720',
      '{"no":"type"}',
      '{"t":"at","ms":1000,"len":2000}',
      'media_kit: VideoOutput: Using H/W rendering.',
      '{"t":"closed","ms":2000,"len":2000}',
    ];
    final got = await popMessages(Stream.value(utf8.encode('${lines.join('\n')}\n'))).toList();
    expect(got.map((m) => m.type), [PopFrom.at, PopFrom.closed]);
    expect(PopMsg.decode('not json'), isNull);
    expect(PopOpen.fromMsg(const PopMsg(PopTo.open)), isNull, reason: 'an open with no link opens nothing');
  });

  test('a message split across reads still arrives whole', () async {
    final line = utf8.encode('${_open().toMsg().encode()}\n');
    final c = StreamController<List<int>>();
    final got = popMessages(c.stream).toList();
    c
      ..add(line.sublist(0, 17))
      ..add(line.sublist(17, 90))
      ..add(line.sublist(90));
    await c.close();
    expect(PopOpen.fromMsg((await got).single)?.url, _link);
  });
}

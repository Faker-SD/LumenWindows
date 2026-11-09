import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/popout_open.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/watch_look.dart';

import 'quiet_store.dart';

// Progress in Movies & Shows (the timeline, its dot, how far an episode got)
// is never plain white: the profile's own color, or Vesper's own while that
// is left on White.

void main() {
  late Store store;
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vtint');
    store = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    store.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<Color> tint(WidgetTester t, {Color app = const Color(0xFF2F6BD8)}) async {
    late Color got;
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(app),
          home: Builder(
            builder: (c) {
              got = progressTint(c);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return got;
  }

  testWidgets('left on White, progress takes Vesper\'s own color', (t) async {
    expect(await tint(t), const Color(0xFF2F6BD8));
  });

  testWidgets('a color picked in Look is the one progress uses', (t) async {
    store.setWatchLook(const WatchLook(accent: WAccent.crimson));
    expect(await tint(t), WAccent.crimson.color);
  });

  test('the pop-out window is told the color with the stream', () {
    final o = PopOpen.fromMsg(const PopOpen(url: 'https://cdn.example.test/x', title: 'X', tint: 0xFFE53935).toMsg());
    expect(o?.tint, 0xFFE53935);
  });
}

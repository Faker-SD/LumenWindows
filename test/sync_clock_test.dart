import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sync/film_hold.dart';

void main() {
  var syncs = 0;
  late SyncClock clock;
  Future<void>? now;
  setUp(() {
    syncs = 0;
    now = null;
    filmPlaying = placeUnsent = false;
    clock = SyncClock(() async => syncs++, running: () => now);
  });
  tearDown(() => clock.stop());
  tearDown(() => filmPlaying = placeUnsent = false);

  testWidgets('the first sync comes six seconds after opening, whatever moves meanwhile', (t) async {
    clock.start();
    for (var i = 0; i < 7; i++) {
      clock.moved();
      await t.pump(const Duration(seconds: 1));
    }
    expect(syncs, 1);
    clock.stop();
  });

  testWidgets('changes one after another still go 45 seconds after the first', (t) async {
    for (var i = 0; i < 46; i++) {
      clock.moved();
      await t.pump(const Duration(seconds: 1));
    }
    expect(syncs, 1);
    await t.pump(const Duration(seconds: 45));
  });

  testWidgets('what was just watched goes at once, but not over the next film', (t) async {
    clock.watched();
    await t.pump(const Duration(seconds: 2));
    expect(syncs, 1);
    filmPlaying = true;
    clock.watched();
    clock.moved();
    await t.pump(const Duration(minutes: 1));
    expect(syncs, 1);
  });

  test('closing waits for what was watched, after a sync already going', () async {
    await clock.closing();
    expect(syncs, 0, reason: 'nothing to send: Lumen closes at once');
    placeUnsent = true;
    final going = Completer<void>();
    now = going.future;
    final closed = clock.closing();
    await Future<void>.delayed(Duration.zero);
    expect(syncs, 0);
    going.complete();
    await closed;
    expect(syncs, 1);
  });

  test('a server that never answers does not keep Lumen open', () async {
    placeUnsent = true;
    final stuck = SyncClock(() => Completer<void>().future, running: () => null);
    await stuck.closing(most: const Duration(milliseconds: 20));
  });
}

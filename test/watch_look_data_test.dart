import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwl');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('starts like the mockup', () {
    final l = s.watchLook;
    expect(l.accent, WAccent.white);
    expect(l.pureBlack, isFalse);
    expect(l.banner, WBanner.changes);
    expect(l.posters, WPosterSize.medium);
    expect(l.names, isTrue, reason: 'names and years under posters, as Nuvio');
    expect(WatchLook.fromJson({'accent': 'ocean'}).names, isTrue, reason: 'a look saved before names had a say keeps them on');
    expect(l.hoverAfter, const Duration(milliseconds: 1500), reason: 'the first card waits a second and a half, as the owner asked on 2026-11-09');
    expect(WatchLook.fromJson({'hover': 2000}).hoverAfter, const Duration(seconds: 2), reason: 'a time a profile saved is kept');
    expect(WatchLook.fromJson({'hover': 150}).hoverAfter, watchHoverDefault, reason: 'the old default moves to the new one');
    expect(l.corners, WCorners.round);
    expect(l.background, const Color(0xFF0D0D0D));
    expect(l.posterWidth(tv: false), 176);
  });

  test('each choice is kept, and read back', () {
    s.setWatchLook(s.watchLook.copyWith(accent: WAccent.crimson, pureBlack: true, banner: WBanner.off, posters: WPosterSize.large, names: false, hoverAfter: Duration.zero, corners: WCorners.square));
    final l = s.watchLook;
    expect(l.accent, WAccent.crimson);
    expect(l.accent.color, const Color(0xFFE53935));
    expect(l.background, const Color(0xFF000000));
    expect(l.banner, WBanner.off);
    expect(l.posterWidth(tv: false), greaterThan(176));
    expect(l.names, isFalse);
    expect(l.hoverAfter, Duration.zero);
    expect(l.posterRadius, 0);
  });

  test('each profile has its own look', () {
    s.setWatchLook(s.watchLook.copyWith(accent: WAccent.ocean));
    s.switchProfile(s.createProfile('Sam')!);
    expect(s.watchLook.accent, WAccent.white);
  });

  test('text on the accent stays readable', () {
    expect(WAccent.white.onColor, const Color(0xFF111111));
    expect(WAccent.violet.onColor, const Color(0xFFFFFFFF));
  });

  test('a broken saved value falls back, never throws', () {
    s.db.execute("INSERT OR REPLACE INTO me.person_pref (name, value) VALUES ('watch.look', '{bad')");
    expect(s.watchLook.accent, WAccent.white);
  });
}

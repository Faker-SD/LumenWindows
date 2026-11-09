import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/popout.dart';

void main() {
  late Directory dir;
  late Store s;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vps');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
  });
  tearDown(() {
    previewVolumeChoice.value = null;
    s.dispose();
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows can still hold the database for a moment.
    }
  });

  test('previews start as the setting says, quiet by default', () {
    expect(previewVolume(s), 0);
    expect(previewSoundOn(s), isFalse);
    s.setPref(previewSoundPref, '1');
    expect(previewVolume(s), 100);
  });

  test('a volume set over one preview carries to the next, whatever the setting', () {
    previewVolumeChoice.value = 40;
    expect(previewVolume(s), 40, reason: 'the setting says quiet, but the person turned it up');
    s.setPref(previewSoundPref, '1');
    previewVolumeChoice.value = 0;
    expect(previewSoundOn(s), isFalse);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/update_safety_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/updates.dart';

import 'quiet_store.dart';

void main() {
  late Directory dir;
  late Store s;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('vsafe');
    s = quietStore(p.join(dir.path, 'vesper.db'), dir.path);
  });
  tearDown(() async {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  List<String> stars(String file) {
    final db = sqlite3.open(file, mode: OpenMode.readOnly);
    try {
      return [for (final r in db.select('SELECT item_id FROM star ORDER BY item_id')) r['item_id'] as String];
    } finally {
      db.close();
    }
  }

  test('before an update, a whole copy of the library and every profile is saved', () async {
    s.setPref('accent', 'Gold');
    final first = s.profiles().first.id;
    s.toggleStar('s1:mine');
    final kid = s.createProfile('Sam')!;
    s.switchProfile(kid);
    s.toggleStar('s1:theirs');
    s.switchProfile(first);

    final copy = await s.copyBeforeUpdate('0.2.0');

    final lib = sqlite3.open(p.join(copy, 'vesper.db'), mode: OpenMode.readOnly);
    expect(lib.select("SELECT value FROM pref WHERE name = 'accent'").single['value'], 'Gold');
    expect(lib.select('SELECT id FROM profile').length, 2);
    lib.close();
    expect(stars(p.join(copy, 'profiles', '$first.db')), ['s1:mine'], reason: 'the open profile, copied while in use');
    expect(stars(p.join(copy, 'profiles', '$kid.db')), ['s1:theirs'], reason: 'a closed profile, copied as it is');
  });

  test('only the newest two copies are kept', () async {
    for (final v in ['0.2.0', '0.3.0', '0.4.0']) {
      await s.copyBeforeUpdate(v);
      // Far enough apart for the folders' times to differ.
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    final left = Directory(s.updateCopiesDir).listSync().map((e) => p.basename(e.path)).toList()..sort();
    expect(left, ['to-0.3.0', 'to-0.4.0']);
  });

  test('if the copy cannot be saved, the update stops and nothing installs', () async {
    final body = utf8.encode('pretend installer');
    final u = Update(version: '0.9.0', notes: '', url: 'https://github.com/Anarr9/vesper-releases/releases/download/v0.9.0/Vesper-Setup.exe', sha256: sha256.convert(body).toString(), size: body.length);
    final run = UpdateRun()..beforeInstall = (_) async => throw const FileSystemException('disk full');
    final served = MockClient.streaming((r, _) async => http.StreamedResponse(Stream.value(body), 200, contentLength: body.length));
    // Had it gone on, the installer would have started and this test would have ended there.
    await run.start(u, into: Directory(p.join(dir.path, 'dl')), client: served);
    expect(run.stage, UpdateStage.failed);
    expect(run.problem, contains('could not save a copy of your settings'));
  });
}

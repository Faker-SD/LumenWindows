import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data_folder.dart';

void main() {
  late Directory appData;
  setUp(() => appData = Directory.systemTemp.createTempSync('vesper-appdata-'));
  tearDown(() => appData.deleteSync(recursive: true));

  String home(String name) => p.join(appData.path, dataCompany, dataProduct, name);
  String stray(String name) => p.joinAll([appData.path, ...strayDataParts, name]);
  void put(String path, String text) => File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  test('the exe keeps the names that place the data folder', () {
    // Changing either one moved everyone to an empty folder in 0.1.1.
    final rc = File('windows/runner/Runner.rc').readAsStringSync();
    expect(rc, contains('VALUE "CompanyName", "$dataCompany" "\\0"'));
    expect(rc, contains('VALUE "ProductName", "$dataProduct" "\\0"'));
  });

  test('data only in the stray folder moves into place, passwords and profiles with it', () async {
    put(stray('vesper.db'), 'db');
    put(stray('vesper.db-wal'), 'wal');
    put(stray('flutter_secure_storage.dat'), 'keys');
    put(stray(p.join('profiles', '1.db')), 'me');
    await bringBackDataFolder(appData.path);
    expect(File(home('vesper.db')).readAsStringSync(), 'db');
    expect(File(home('vesper.db-wal')).readAsStringSync(), 'wal');
    expect(File(home('flutter_secure_storage.dat')).readAsStringSync(), 'keys');
    expect(File(home(p.join('profiles', '1.db'))).readAsStringSync(), 'me');
    expect(File(stray('vesper.db')).existsSync(), isFalse);
  });

  test('with both folders holding a database, the original stays and the other is left alone', () async {
    put(home('vesper.db'), 'original');
    put(home('flutter_secure_storage.dat'), 'original keys');
    put(stray('vesper.db'), 'later');
    await bringBackDataFolder(appData.path);
    expect(File(home('vesper.db')).readAsStringSync(), 'original');
    expect(File(home('flutter_secure_storage.dat')).readAsStringSync(), 'original keys');
    expect(File(stray('vesper.db')).readAsStringSync(), 'later');
  });

  test('an original folder with no database, only a log, gets the stray data copied in', () async {
    put(home(p.join('logs', 'vesper.log')), 'old log');
    put(stray('vesper.db'), 'db');
    put(stray(p.join('logs', 'vesper.log')), 'new log');
    await bringBackDataFolder(appData.path);
    expect(File(home('vesper.db')).readAsStringSync(), 'db');
    expect(File(home(p.join('logs', 'vesper.log'))).readAsStringSync(), 'new log');
  });

  test('nothing to bring back: a new install and a copy already in place are left as they are', () async {
    await bringBackDataFolder(appData.path);
    expect(appData.listSync(), isEmpty);
    put(home('vesper.db'), 'db');
    await bringBackDataFolder(appData.path);
    expect(File(home('vesper.db')).readAsStringSync(), 'db');
  });
}

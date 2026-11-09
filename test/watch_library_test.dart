import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', poster: 'https://image.example.test/p.jpg', releaseInfo: '2025');
const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', releaseInfo: '2026-');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwlib');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('saving, newest first, once each, and removing', () async {
    s.saveToLibrary(_film);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    s.saveToLibrary(_show);
    s.saveToLibrary(_film);
    expect(s.watchLibrary().map((m) => m.name), ['The Glass Orchard', 'Northbound'], reason: 'saving again moves it to the front');
    expect(s.inLibrary('movie', 'tt9000001'), isTrue);
    expect(s.watchLibrary().first.poster, 'https://image.example.test/p.jpg');
    expect(s.watchLibrary().first.releaseInfo, '2025');
    s.removeFromLibrary('movie', 'tt9000001');
    expect(s.inLibrary('movie', 'tt9000001'), isFalse);
    expect(s.watchLibrary(type: 'series').single.name, 'Northbound');
    expect(s.watchLibrary(type: 'movie'), isEmpty);
  });

  test('each profile has its own, kids keep none', () {
    s.saveToLibrary(_film);
    s.switchProfile(s.createProfile('Sam')!);
    expect(s.watchLibrary(), isEmpty);
    s.setPin('1234');
    s.switchProfile(s.createProfile('Bea', kids: true)!);
    s.saveToLibrary(_film);
    expect(s.watchLibrary(), isEmpty);
  });
}

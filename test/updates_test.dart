import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/updates.dart';
import 'package:vesper/screens/update_prompt.dart';
import 'package:vesper/ui/look.dart';

void main() {
  final apk = utf8.encode('pretend apk bytes');
  final apkSha = sha256.convert(apk).toString();
  Map<String, Object?> feed({String version = '0.2.0', String? sha}) => {
    'version': version,
    'notes': 'Updates in the app.',
    'windows': {'url': 'https://github.com/Anarr9/vesper-releases/releases/download/v$version/Vesper-Setup.exe', 'sha256': sha ?? apkSha, 'size': apk.length},
    'android': {'url': 'https://github.com/Anarr9/vesper-releases/releases/download/v$version/Vesper.apk', 'sha256': sha ?? apkSha, 'size': apk.length},
  };

  test('versions compare by number, not by text', () {
    expect(compareVersions('0.1.10', '0.1.9'), 1);
    expect(compareVersions('0.1', '0.1.0+3'), 0);
    expect(compareVersions('0.1.0', '0.2.0'), -1);
    expect(compareVersions('1.0.0', '0.9.99'), 1);
  });

  test('a feed offers only a newer, well-formed https build for this device', () {
    expect(updateFrom(feed(), platform: 'windows', current: '0.1.0')!.version, '0.2.0');
    expect(updateFrom(feed(), platform: 'android', current: '0.1.0')!.installable, isTrue);
    expect(updateFrom(feed(), platform: 'windows', current: '0.2.0'), isNull, reason: 'already current');
    expect(updateFrom(feed(), platform: 'windows', current: '0.3.0'), isNull, reason: 'never a step back');
    expect(updateFrom(feed(sha: 'nonsense'), platform: 'windows', current: '0.1.0'), isNull);
    final plain = feed()..['windows'] = {'url': 'http://example.test/x.exe', 'sha256': apkSha};
    expect(updateFrom(plain, platform: 'windows', current: '0.1.0'), isNull, reason: 'https only');
    expect(updateFrom('not a map', platform: 'windows', current: '0.1.0'), isNull);
  });

  test('a Samsung TV hears about an update it has to install by hand', () {
    final u = updateFrom(feed(), platform: 'samsung', current: '0.1.0')!;
    expect(u.version, '0.2.0');
    expect(u.installable, isFalse);
  });

  test('the check reads the feed and stays quiet when it cannot', () async {
    final good = MockClient((r) async => http.Response(jsonEncode(feed()), 200));
    expect((await checkForUpdate(client: good, current: '0.1.0', platform: 'windows'))!.version, '0.2.0');
    final down = MockClient((r) async => http.Response('gone', 404));
    expect(await checkForUpdate(client: down, current: '0.1.0', platform: 'windows'), isNull);
    final broken = MockClient((r) async => throw const SocketException('offline'));
    expect(await checkForUpdate(client: broken, current: '0.1.0', platform: 'windows'), isNull);
    final junk = MockClient((r) async => http.Response('<html>', 200));
    expect(await checkForUpdate(client: junk, current: '0.1.0', platform: 'windows'), isNull);
  });

  testWidgets('the line at the top offers one press on a PC or box, and says how on a Samsung TV', (t) async {
    var hidden = false;
    Future<void> show(Update u) => t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: Align(alignment: Alignment.topCenter, child: UpdateLine(update: u, onHide: () => hidden = true)))));
    await show(updateFrom(feed(), platform: 'windows', current: '0.1.0')!);
    expect(find.text('Vesper 0.2.0 is ready'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing, reason: 'a line, not a pop-up');
    await t.tap(find.bySemanticsLabel('Not now'));
    expect(hidden, isTrue);
    await show(updateFrom(feed(), platform: 'samsung', current: '0.1.0')!);
    expect(find.text('Update now'), findsNothing);
    expect(find.textContaining('Update this TV from a computer'), findsOneWidget);
  });

  testWidgets('a download that does not match says so on the line, and offers to try again', (t) async {
    final dir = Directory.systemTemp.createTempSync('vrun');
    addTearDown(() => dir.deleteSync(recursive: true));
    final u = updateFrom(feed(), platform: 'windows', current: '0.1.0')!;
    final run = UpdateRun();
    final bad = MockClient.streaming((r, _) async => http.StreamedResponse(Stream.value(utf8.encode('not it')), 200));
    await t.runAsync(() => run.start(u, into: dir, client: bad));
    expect(run.stage, UpdateStage.failed);
    expect(run.problem, 'The download was damaged. Try again.');
    expect(dir.listSync(), isEmpty, reason: 'nothing damaged is kept, let alone run');
    // The shared one, as the line reads it.
    await t.runAsync(() => updateRun.start(u, into: dir, client: bad));
    await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: UpdateLine(update: u, onHide: () {}))));
    expect(find.text('The download was damaged. Try again.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  group('the download', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('vupdate'));
    tearDown(() => dir.deleteSync(recursive: true));

    MockClient serving(List<int> body) => MockClient.streaming((r, _) async => http.StreamedResponse(Stream.value(body), 200, contentLength: body.length));

    test('keeps a file that matches the feed, and reports progress', () async {
      final seen = <double>[];
      final f = await downloadUpdate(updateFrom(feed(), platform: 'windows', current: '0.1.0')!, dir, client: serving(apk), progress: seen.add);
      expect(f.readAsBytesSync(), apk);
      expect(seen.last, 1.0);
    });

    test('deletes a file that does not match, and never hands it on', () async {
      final u = updateFrom(feed(), platform: 'windows', current: '0.1.0')!;
      await expectLater(downloadUpdate(u, dir, client: serving(utf8.encode('something else'))), throwsA(isA<UpdateFailed>()));
      expect(dir.listSync(), isEmpty);
    });

    test('a failed download leaves nothing behind', () async {
      final u = updateFrom(feed(), platform: 'windows', current: '0.1.0')!;
      final down = MockClient.streaming((r, _) async => http.StreamedResponse(const Stream.empty(), 503));
      await expectLater(downloadUpdate(u, dir, client: down), throwsA(isA<UpdateFailed>()));
      expect(dir.listSync(), isEmpty);
    });
  });
}

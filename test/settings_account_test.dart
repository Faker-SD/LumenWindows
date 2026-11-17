import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/screens/watch/watch_account.dart';
import 'package:vesper/ui/look.dart';

// Live TV's Settings carry the same Vesper account as Movies & Shows' (the
// owner, 2026-11-17): one sign-in brings the sources, with their sign-ins.
void main() {
  testWidgets('Live TV Settings has Account, showing the Vesper account in the page', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1400, 1000);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vaccount');
    final store = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        store.dispose();
      });
      dir.deleteSync(recursive: true);
    });
    expect(settingsSections.map((s) => s.$1), contains('Account'));
    expect(settingsGroups.first.$2, ['Overview', 'Account'], reason: 'near the top, where it is easy to find');
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(accentFrom(null)),
          home: Scaffold(body: SettingsSection('Account', onOpenSource: (_) {})),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(WatchAccount), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing, reason: 'the page has its own way back; no second header');
    expect(t.takeException(), isNull);
  });
}

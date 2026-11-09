import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/channel_dialogs.dart' show showAddToGroup;
import 'package:vesper/screens/for_you_add.dart';
import 'package:vesper/screens/for_you_setup.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  previewsOff = true;
  late Store s;
  late Directory dir;
  var n = 0;

  void channel(String id, String name) => s.db.execute(
    "INSERT INTO item (id, source_id, kind, number, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0)",
    [id, ++n, name, name, id],
  );

  Future<void> open(WidgetTester t, Widget page, {Size size = const Size(1400, 900)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final st = await t.runAsync(() async {
      await _font('Segoe UI', [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
      await _font('MaterialIcons', [r'C:\Users\benbn\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
      dir = Directory.systemTemp.createTempSync('vfs');
      final store = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return store;
    });
    s = st!;
    n = 0;
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u')");
    channel('kgo', 'KGO HD');
    channel('bay', 'NBC Bay Area');
    channel('espn', 'ESPN');
    channel('cnn', 'CNN');
    channel('cbs13', 'CBS 13');
    channel('other', 'Cooking Weekly');
    markStations(s.db);
    if (page is! Builder) s.setForYouSetup('done');
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => Scaffold(body: page)), GoRoute(path: '/play', builder: (_, _) => const Scaffold(body: Text('playing')))]);
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp.router(theme: buildTheme(Color(accents[defaultAccent]!)), routerConfig: router)));
    await t.pump();
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => s.dispose());
      dir.deleteSync(recursive: true);
    });
  }

  testWidgets('Live lists For You first, with headings and the guesses last', (t) async {
    await open(t, const LiveScreen());
    s.setForYouSetup('done');
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    await t.pumpAndSettle();
    expect(find.text('For You'), findsOneWidget);
    await t.tap(find.text('For You'));
    await t.pumpAndSettle();
    expect(find.text('San Francisco'), findsOneWidget);
    expect(find.text('Sports'), findsOneWidget);
    expect(find.text('News'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Maybe for you'), 200, scrollable: find.byType(Scrollable).at(1));
    expect(find.textContaining('no city'), findsOneWidget);
    expect(find.text('Keep'), findsOneWidget);
  });

  testWidgets('Live asks where you live when For You has no place', (t) async {
    await open(t, const LiveScreen());
    s.setForYouSetup('skipped');
    s.composeForYou();
    await t.pumpAndSettle();
    await t.tap(find.text('For You'));
    await t.pumpAndSettle();
    expect(find.text('Tell Vesper where you live, and your local stations come first.'), findsOneWidget);
    await t.tap(find.text('Set up'));
    await t.pumpAndSettle();
    expect(find.text('Where do you live?'), findsOneWidget);
  });

  testWidgets('a Kids profile has no For You in Live', (t) async {
    await open(t, const LiveScreen());
    s.setForYouSetup('done');
    s.db.execute('UPDATE profile SET kids = 1 WHERE active = 1');
    s.composeForYou();
    await t.pumpAndSettle();
    expect(find.text('For You'), findsNothing);
  });

  testWidgets('the setup saves a place, sports and teams', (t) async {
    await open(t, Builder(builder: (c) => Center(child: TextButton(onPressed: () => showForYouSetup(c), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Step 1 of 3'), findsOneWidget);
    await t.tap(find.text('Pick your state'));
    await t.pumpAndSettle();
    await t.tap(find.text('California').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'San Fr');
    await t.pumpAndSettle();
    await t.tap(find.text('San Francisco'));
    await t.pumpAndSettle();
    expect(find.text('Found 2 channels from San Francisco in your sources'), findsOneWidget);
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Sports you follow'), findsOneWidget);
    await t.tap(find.text('Basketball'));
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Golden State Warriors'), findsOneWidget);
    await t.tap(find.text('Golden State Warriors'));
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(s.forYouPlace?.label, 'San Francisco, CA');
    expect(s.favoriteSports, contains('Basketball'));
    expect(s.followed, contains('NBA:GS'));
    expect(s.forYouSetup, 'done');
  });

  testWidgets('closing the setup counts as skipped, so it is offered once', (t) async {
    await open(t, Builder(builder: (c) => Center(child: TextButton(onPressed: () => showForYouSetup(c), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(s.forYouSetup, 'skipped');
  });

  testWidgets('Add channels finds a channel and adds it', (t) async {
    await open(t, Builder(builder: (c) => Center(child: TextButton(onPressed: () => showAddToForYou(c), child: const Text('go')))));
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.db.execute("INSERT INTO find (kind, ref, text) VALUES ('live', 'other', 'Cooking Weekly')");
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'cooking');
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(find.text('Cooking Weekly'), findsOneWidget);
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    expect(find.text('Added'), findsOneWidget);
    expect(s.inForYou('other'), isTrue);
  });

  testWidgets('Add to group offers For You for ticked channels', (t) async {
    await open(t, Builder(builder: (c) => Center(child: TextButton(onPressed: () => showAddToGroup(c, ids: {'other'}), child: const Text('go')))));
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('For You'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.inForYou('other'), isTrue);
  });

  testWidgets('Settings has a For You section', (t) async {
    await open(t, const SettingsSection('For You', onOpenSource: _none));
    s.setForYouPlace(const ForYouPlace('US', city: 'Sacramento', state: 'CA'));
    await t.pumpAndSettle();
    expect(find.text('Sacramento, CA'), findsOneWidget);
    expect(find.text('Show nearby cities'), findsOneWidget);
    expect(find.text('Start over'), findsWidgets);
  });
}

void _none(int _) {}

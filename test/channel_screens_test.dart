import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/for_you_data.dart' show forYouGroup;
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/guide_list.dart';
import 'package:vesper/screens/guide_preview.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/live_side.dart' show LiveSidebar;
import 'package:vesper/screens/matches.dart';
import 'package:vesper/ui/look.dart';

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
  late GoRouter router;
  late int news;

  void channel(String id, String title, int number, int cat, {String? guide, String? how}) => s.db.execute(
    "INSERT INTO item (id, source_id, kind, category_id, number, name, title, guide_id, guide_how, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, ?, 0)",
    [id, cat, number, title, title, guide, how, title.toLowerCase()],
  );

  int cat(String name) {
    s.db.execute("INSERT INTO category (source_id, kind, name) VALUES (1, 'live', ?)", [name]);
    return s.db.lastInsertRowId;
  }

  void show(String guide, int start, int end, String title, [String? blurb]) =>
      s.db.execute('INSERT INTO listing (guide_id, start_at, end_at, title, blurb) VALUES (?, ?, ?, ?, ?)', [guide, start, end, title, blurb]);

  Future<void> open(WidgetTester t, String at) async {
    t.view.physicalSize = const Size(916, 582);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final st = await t.runAsync(() async {
      await _font('Segoe UI', [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
      await _font('MaterialIcons', [r'C:\Users\benbn\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
      dir = Directory.systemTemp.createTempSync('vu');
      final store = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return store;
    });
    s = st!;
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u')");
    news = cat('News');
    channel('c1', 'News One', 1, news, guide: 'g1', how: 'id');
    channel('c2', 'Sport Two', 2, cat('Sports'), guide: 'g2', how: 'token');
    channel('c3', 'Film Three', 3, cat('US | Film'));
    channel('c4', 'Mystery', 4, cat('US | Local'));
    final now = nowS();
    // Ends before midnight, so near the end of a day it still belongs to today.
    final todayEnds = dayAfter(dayStart(now)) - 60;
    final reportEnds = now + 3000 < todayEnds ? now + 3000 : todayEnds;
    show('g1', reportEnds - 3600, reportEnds, 'Morning Report', 'The news of the day.');
    show('g1', dayAfter(dayStart(now)) + 3600, dayAfter(dayStart(now)) + 7200, 'Tomorrow Show');
    show('g2', now - 600, now + 3000, 'Matchday');
    show('g3', now - 600, now + 3000, 'The Long Road');
    s.db.execute("INSERT INTO guide_name (name, guide_id) VALUES ('news one', 'g1'), ('sport two', 'g2'), ('us film three', 'g3'), ('mystery box', 'g3')");

    GoRoute page(String path, Widget w) => GoRoute(path: path, builder: (_, _) => Scaffold(body: w));
    router = GoRouter(
      initialLocation: at,
      routes: [
        page('/live', const LiveScreen()),
        page('/guide', const GuideScreen()),
        page('/matches', const MatchesScreen()),
        GoRoute(path: '/multiview', builder: (_, st) => Scaffold(body: Text('multi ${st.uri.queryParameters['add']}'))),
        GoRoute(path: '/play', builder: (_, _) => const Scaffold(body: Text('playing'))),
      ],
    );
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp.router(theme: buildTheme(Color(accents[defaultAccent]!)), routerConfig: router)));
    await t.pump();
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        s.dispose();
      });
    });
  }

  String at() => router.routeInformationProvider.value.uri.toString();

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  group('guide', () {
    testWidgets('a click shows details and starts nothing', (t) async {
      await open(t, '/guide');
      await tap(t, find.text('Morning Report'));
      expect(at(), '/guide');
      expect(find.text('The news of the day.'), findsOneWidget);
      expect(find.textContaining('1 hr 0 min'), findsOneWidget);
      for (final b in ['Watch', 'Record', 'Star']) {
        expect(find.text(b), findsOneWidget, reason: b);
      }
      await tap(t, find.text('Record'));
      expect(s.sql('SELECT item_id, title FROM capture'), [{'item_id': 'c1', 'title': 'Morning Report'}]);
      await tap(t, find.text('Star'));
      expect(s.channelRow('c1')!['starred'], 1);
      await tap(t, find.text('Watch'));
      expect(find.text('playing'), findsOneWidget);
    });

    testWidgets('jumps between days and back to now', (t) async {
      await open(t, '/guide');
      expect(find.text('Tomorrow Show'), findsNothing);
      await tap(t, find.text('Tomorrow'));
      expect(find.text('Morning Report'), findsNothing);
      await t.drag(find.byType(SingleChildScrollView).last, const Offset(4000, 0));
      await t.pumpAndSettle();
      expect(find.text('Tomorrow Show'), findsOneWidget);
      await tap(t, find.text('Now'));
      expect(find.text('Morning Report'), findsOneWidget);
    });

    testWidgets('filters by starred, group and guide', (t) async {
      await open(t, '/guide');
      expect(find.text('Fix match'), findsWidgets);
      Future<void> flipNoGuide() async {
        await tap(t, find.text('Options'));
        await tap(t, find.text('Hide channels without a guide'));
        await t.tapAt(const Offset(4, 4));
        await t.pumpAndSettle();
      }

      await flipNoGuide();
      expect(find.text('Fix match'), findsNothing);
      expect(find.text('2 channels'), findsOneWidget);
      await flipNoGuide();
      s.toggleStar('c2');
      await t.pump();
      await tap(t, find.text('Starred'));
      expect(find.text('1 channels'), findsOneWidget);
      await tap(t, find.text('Starred'));
      await tap(t, find.text('All channels'));
      await tap(t, find.text('Sports'));
      expect(find.text('Sport Two'), findsOneWidget);
      expect(find.text('News One'), findsNothing);

      // The pick stays: the Guide opens on Sports again next time.
      router.go('/live');
      await t.pumpAndSettle();
      router.go('/guide');
      await t.pumpAndSettle();
      expect(find.text('Sport Two'), findsOneWidget);
      expect(find.text('News One'), findsNothing, reason: 'still Sports');
      await tap(t, find.text('Sports'));
      expect(find.text('For You'), findsOneWidget, reason: 'For You can be the Guide too');
      await tap(t, find.text('All channels'));
      expect(keptGuideList(s), isNull);
      expect(find.text('News One'), findsOneWidget);
    });

    test('a kept list that is gone falls back to All channels', () async {
      final d = Directory.systemTemp.createTempSync('vgl');
      final st = Store(p.join(d.path, 'v.db'), d.path, d.path);
      addTearDown(() {
        st.dispose();
        d.deleteSync(recursive: true);
      });
      st.setPref(guideListPref, 'g:999');
      expect(keptGuideList(st), isNull);
      st.setPref(guideListPref, 'starred');
      expect(keptGuideList(st)?.label, 'Starred');
      st.setPref(guideListPref, 'for-you');
      expect(keptGuideList(st)?.view.myGroup, forYouGroup);
    });

    test('For You keeps Live\'s order in the Guide, even with starred first on', () {
      expect(keepsOwnOrder(const ChannelView(myGroup: forYouGroup)), isTrue);
      expect(keepsOwnOrder(const ChannelView(recent: true)), isTrue);
      expect(keepsOwnOrder(const ChannelView()), isFalse);
      expect(keepsOwnOrder(const ChannelView(myGroup: 3)), isFalse);
    });

    testWidgets('an empty row offers a fix that lands on that channel', (t) async {
      await open(t, '/guide');
      expect(find.text('No guide for this channel'), findsWidgets);
      await tap(t, find.text('Fix match'));
      expect(at(), '/matches?focus=c3');
      expect(find.text('Review matches'), findsOneWidget);
      expect(find.text('Film Three'), findsWidgets);
    });

    testWidgets('builds only the rows on screen out of 5,000', (t) async {
      await open(t, '/guide');
      s.db.execute('BEGIN');
      for (var i = 10; i < 5000; i++) {
        channel('x$i', 'Extra $i', i, news);
      }
      s.db.execute('COMMIT');
      s.changed();
      await t.pump();
      expect(find.text('5000 channels'), findsNothing, reason: 'hidden channels are not counted here');
      expect(find.text('Fix match').evaluate().length, lessThan(16));
    });
  });

  group('live', () {
    testWidgets('sidebar counts groups and shelves', (t) async {
      await open(t, '/live');
      s.toggleStar('c1');
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('c2', 1)");
      s.changed();
      await t.pump();
      // The provider's groups sit below Live sports now, For You and the lists, past a short window's fold.
      final side = find.descendant(of: find.byType(LiveSidebar), matching: find.byType(Scrollable)).first;
      await t.scrollUntilVisible(find.descendant(of: find.byType(LiveSidebar), matching: find.text('UNITED STATES')), 120, scrollable: side);
      // The two US groups fold under their country.
      for (final n in ['All channels', 'Starred', 'Recently watched', 'News', 'Sports', 'UNITED STATES']) {
        expect(find.text(n), findsWidgets, reason: n);
      }
      await tap(t, find.text('Recently watched'));
      expect(find.text('1 channels'), findsOneWidget);
      expect(find.text('Sport Two'), findsOneWidget);
      await tap(t, find.text('Sports'));
      expect(find.text('Sport Two'), findsOneWidget);
      expect(find.text('News One'), findsNothing);
      // A press on the country lists all of it and opens it, with its groups under it.
      expect(find.text('Film'), findsNothing);
      await tap(t, find.text('UNITED STATES'));
      expect(find.text('2 channels'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Local'), 120, scrollable: side);
      expect(find.text('Film'), findsOneWidget);
      expect(find.text('Local'), findsOneWidget);
      // A second press closes it.
      await tap(t, find.text('UNITED STATES'));
      expect(find.text('Film'), findsNothing);
    });

    testWidgets('groups are dragged or sorted into order right in Live, and the order stays', (t) async {
      await open(t, '/live');
      List<String> order() => [for (final g in s.categories('live')) '${g['name']}'];
      expect(order(), ['News', 'Sports', 'US | Film', 'US | Local']);
      await tap(t, find.text('Arrange groups'));
      expect(find.text('Clean up'), findsNothing, reason: 'the panel is given over to arranging');
      await tap(t, find.text('A to Z'));
      expect(order(), ['News', 'Sports', 'US | Film', 'US | Local']);
      final from = t.getCenter(find.text('US | Local').last);
      final to = t.getCenter(find.text('News').last);
      final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await t.pump(kLongPressTimeout);
      final step = (to - from - const Offset(0, 20)) / 10;
      for (var i = 0; i < 10; i++) {
        await g.moveBy(step);
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(order().first, 'US | Local', reason: 'dragged to the top, and saved at once');
      await tap(t, find.text('Provider order'));
      expect(order(), ['News', 'Sports', 'US | Film', 'US | Local']);
      await tap(t, find.text('Done'));
      expect(find.text('Clean up'), findsOneWidget);
    });

    testWidgets('a group is dragged straight in the list, with no Arrange step', (t) async {
      await open(t, '/live');
      List<String> order() => [for (final g in s.categories('live')) '${g['name']}'];
      expect(order(), ['News', 'Sports', 'US | Film', 'US | Local']);
      Finder inSide(String name) => find.descendant(of: find.byType(LiveSidebar), matching: find.text(name));
      await t.scrollUntilVisible(inSide('UNITED STATES'), 120, scrollable: find.descendant(of: find.byType(LiveSidebar), matching: find.byType(Scrollable)).first);
      await t.pumpAndSettle();
      final from = t.getCenter(inSide('UNITED STATES'));
      final to = t.getCenter(inSide('News'));
      final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 50));
      final step = (to - from) / 10;
      for (var i = 0; i < 10; i++) {
        await g.moveBy(step);
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(order(), ['US | Film', 'US | Local', 'News', 'Sports'], reason: 'the country moves whole: dropped on News, it goes before it, saved at once');
      expect(find.text('Clean up'), findsOneWidget, reason: 'the list stayed as it was');
    });

    testWidgets('digits show what is typed and say when nothing matches', (t) async {
      await open(t, '/live');
      await simulateKeyDownEvent(LogicalKeyboardKey.digit9);
      await simulateKeyUpEvent(LogicalKeyboardKey.digit9);
      await simulateKeyDownEvent(LogicalKeyboardKey.numpad8);
      await simulateKeyUpEvent(LogicalKeyboardKey.numpad8);
      await t.pump();
      expect(find.text('98'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1400));
      expect(find.text('No channel 98'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1400));
      expect(find.text('No channel 98'), findsNothing);
    });

    testWidgets('digits go to the filter box while it has focus', (t) async {
      await open(t, '/live');
      await t.tap(find.byType(TextField));
      await t.pump();
      await simulateKeyDownEvent(LogicalKeyboardKey.digit5);
      await simulateKeyUpEvent(LogicalKeyboardKey.digit5);
      await t.pump();
      expect(find.text('5'), findsNothing);
    });

    testWidgets('menu shows every action and renames in place', (t) async {
      await open(t, '/live');
      await tap(t, find.byTooltip('Channel options'));
      for (final b in ['Watch', 'Open in Multi', 'Star', 'Rename', 'Hide channel', 'Hide group News']) {
        expect(find.text(b), findsOneWidget, reason: b);
      }
      await tap(t, find.text('Rename'));
      await t.enterText(find.byType(TextField).last, 'My News');
      await tap(t, find.text('Save'));
      expect(find.text('My News'), findsOneWidget);
      expect(find.text('News One'), findsNothing);
    });

    testWidgets('right click opens the same menu, and Multi gets the channel', (t) async {
      await open(t, '/live');
      await t.tap(find.text('News One'), buttons: kSecondaryMouseButton);
      await t.pumpAndSettle();
      await tap(t, find.text('Open in Multi'));
      expect(find.text('multi c1'), findsOneWidget);
    });

    testWidgets('hiding a channel can be undone', (t) async {
      await open(t, '/live');
      await tap(t, find.byTooltip('Channel options'));
      await tap(t, find.text('Hide channel'));
      expect(find.text('News One'), findsNothing);
      await tap(t, find.text('Undo'));
      expect(find.text('News One'), findsOneWidget);
    });

    testWidgets('hiding the group on screen falls back to all channels', (t) async {
      await open(t, '/live');
      await tap(t, find.text('News'));
      await tap(t, find.byTooltip('Channel options'));
      await tap(t, find.text('Hide group News'));
      expect(find.text('Sport Two'), findsOneWidget);
      expect(find.text('3 channels'), findsOneWidget);
    });

    testWidgets('clean up hides by prefix in one step, and hidden items restore', (t) async {
      await open(t, '/live');
      s.hideChannel('c1');
      await t.pump();
      await tap(t, find.text('Clean up'));
      await tap(t, find.text('Country or language'));
      await tap(t, find.text('US').last);
      expect(find.text('2 groups, 2 channels'), findsOneWidget);
      await tap(t, find.text('Hide'));
      expect(s.channelTotal(const ChannelView()), 1);
      expect(find.text('Film Three'), findsNothing);

      await tap(t, find.text('Clean up'));
      await tap(t, find.text('Hidden'));
      expect(find.text('US | Film'), findsOneWidget);
      expect(find.text('News One'), findsOneWidget);
      await tap(t, find.text('Restore'));
      await tap(t, find.text('Restore').last);
      expect(s.hiddenChannelCount() + s.hiddenGroups().length, 1);
    });

    testWidgets('clean up by kind and by a single group', (t) async {
      await open(t, '/live');
      await tap(t, find.text('Clean up'));
      await tap(t, find.text('Kind'));
      expect(find.text('Sports'), findsWidgets);
      await tap(t, find.text('Groups'));
      await t.enterText(find.byType(TextField).last, 'local');
      await t.pumpAndSettle();
      await t.tap(find.text('US | Local').last);
      await t.pumpAndSettle();
      expect(find.text('1 group, 1 channels'), findsOneWidget);
    });
  });

  group('matches', () {
    // Counts and pages arrive from other isolates, in a few steps.
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pumpAndSettle();
    }

    Future<void> press(WidgetTester t, Finder f) async {
      await tap(t, f);
      await settle(t);
    }

    Row0 link(String id) => s.sql('SELECT guide_id, guide_how FROM item WHERE id = ?', [id]).first;

    testWidgets('shows the headline, a tab for each list, and one line per channel', (t) async {
      await open(t, '/matches');
      await settle(t);
      expect(find.text('Review matches'), findsOneWidget);
      expect(find.text('2'), findsOneWidget, reason: 'the headline count');
      expect(find.textContaining('of 4 channels that need a guide are matched'), findsOneWidget);
      expect(find.textContaining('2 with a suggestion'), findsOneWidget);
      expect(find.textContaining('stays through every refresh'), findsOneWidget);
      for (final tab in ['Unmatched 2', 'Suggestions 2', 'Low confidence 1', 'Set by hand 0', 'No guide needed 0', 'All 4']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
      expect(find.text('Film Three'), findsOneWidget);
      expect(find.textContaining('Suggested: Us Film Three · 100'), findsOneWidget);
      expect(find.text('Unmatched'), findsNWidgets(2), reason: 'the status column');
      await press(t, find.text('All 4'));
      expect(find.text('Matched'), findsOneWidget);
      expect(find.textContaining('g1, on now: Morning Report'), findsOneWidget);
    });

    testWidgets('a row is one line tall, so far more fit', (t) async {
      await open(t, '/matches');
      await settle(t);
      await press(t, find.text('All 4'));
      final one = t.getTopLeft(find.text('News One'));
      final two = t.getTopLeft(find.text('Sport Two'));
      expect(two.dy - one.dy, 46);
    });

    testWidgets('Accept links the suggestion and counts as your choice', (t) async {
      await open(t, '/matches');
      await settle(t);
      await press(t, find.text('Accept').first);
      expect(link('c3'), {'guide_id': 'g3', 'guide_how': 'manual'});
      expect(find.text('Unmatched 1'), findsOneWidget);
      expect(find.text('Set by hand 1'), findsOneWidget);
    });

    testWidgets('Pick searches the guide and shows what is on', (t) async {
      await open(t, '/matches');
      await settle(t);
      await press(t, find.text('Pick').last);
      await t.enterText(find.byType(TextField).last, 'news one');
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.text('On now: Morning Report'), findsOneWidget);
      await tap(t, find.text('News One').last);
      expect(link('c4'), {'guide_id': 'g1', 'guide_how': 'manual'});
    });

    testWidgets('Lock, Unlock and Clear work on a weak link, and Clear can be undone', (t) async {
      await open(t, '/matches');
      await settle(t);
      await press(t, find.text('Low confidence 1'));
      await press(t, find.text('Clear').first);
      expect(link('c2'), {'guide_id': null, 'guide_how': 'manual'});
      await press(t, find.text('Undo'));
      expect(link('c2'), {'guide_id': 'g2', 'guide_how': 'token'});
      await press(t, find.text('Lock').first);
      expect(link('c2'), {'guide_id': 'g2', 'guide_how': 'manual'});
      expect(find.text('Low confidence 0'), findsOneWidget);
    });

    testWidgets('accepting everything above a score asks first, and can be undone', (t) async {
      await open(t, '/matches');
      await settle(t);
      await press(t, find.text('Suggestions 2'));
      expect(find.text('Accept 1'), findsOneWidget, reason: 'only one suggestion scores 90');
      await tap(t, find.text('Accept 1'));
      expect(find.text('Accept 1 suggestion?'), findsOneWidget);
      expect(link('c3')['guide_id'], isNull, reason: 'nothing happens before the answer');
      await press(t, find.text('Accept all'));
      expect(link('c3'), {'guide_id': 'g3', 'guide_how': 'auto'});
      expect(link('c4')['guide_id'], isNull);
      expect(find.text('Accepted 1 suggestion.'), findsOneWidget);
      await press(t, find.text('Undo'));
      expect(link('c3'), {'guide_id': null, 'guide_how': null});
    });

    testWidgets('the guide time for a source is right here', (t) async {
      await open(t, '/matches');
      await settle(t);
      expect(find.text('Guide time for this source'), findsOneWidget);
      await tap(t, find.byTooltip('15 minutes later'));
      expect(s.sourceGuideShift(1), 15);
      expect(find.text('+00:15'), findsOneWidget);
    });

    testWidgets('a second source adds a choice, and a link can open on one', (t) async {
      await open(t, '/matches');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (2, 'two', 'm3u')");
      s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, feed, seen_at) VALUES ('d1', 2, 'live', 1, 'Delta', 'Delta', 'delta', 0)");
      s.changed();
      await settle(t);
      expect(find.text('All 5'), findsOneWidget);
      expect(find.text('Guide time for this source'), findsNothing);
      await press(t, find.text('two'));
      expect(find.text('All 1'), findsOneWidget);
      expect(find.text('Delta'), findsOneWidget);
      expect(find.text('Guide time for this source'), findsOneWidget);
    });

    testWidgets('it opens on the source a link names', (t) async {
      await open(t, '/matches?source=1');
      await settle(t);
      expect(find.text('All 4'), findsOneWidget);
    });
  });
}

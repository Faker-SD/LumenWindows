import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/channel_edit_data.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/my_group_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/player_prefs.dart' show picturePref, zoomPref;
import 'package:vesper/core/db.dart';
import 'package:vesper/core/guide_kind.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/channels_section.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/guide_preview.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/multi_picker.dart';
import 'package:vesper/screens/player.dart';
import 'package:vesper/screens/source_page.dart' show SettingLine;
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
  late GoRouter router;
  late int news;
  late int sport;
  Object? played;

  void channel(String id, String title, int number, int cat, {String? guide, int catchup = 0, int source = 1}) => s.db.execute(
    "INSERT INTO item (id, source_id, kind, category_id, number, name, title, guide_id, feed, catchup_days, seen_at) VALUES (?, ?, 'live', ?, ?, ?, ?, ?, ?, ?, 0)",
    [id, source, cat, number, title, title, guide, title.toLowerCase(), catchup],
  );

  int cat(String name) {
    s.db.execute("INSERT INTO category (source_id, kind, name) VALUES (1, 'live', ?)", [name]);
    return s.db.lastInsertRowId;
  }

  void show(String guide, int start, int end, String title, {String? kind}) => s.db.execute('INSERT INTO listing (guide_id, start_at, end_at, title, kind) VALUES (?, ?, ?, ?, ?)', [guide, start, end, title, kind]);

  List<String> order(ChannelView v) => [for (final r in s.channelPage(v, limit: 50)) r['id'] as String];

  Future<void> open(WidgetTester t, String at) async {
    t.view.physicalSize = const Size(1500, 950);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = (await t.runAsync(() async => Directory.systemTemp.createTempSync('vui')))!;
    final st = await t.runAsync(() async {
      await _font('Segoe UI', [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
      await _font('MaterialIcons', [r'C:\Users\benbn\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
      final store = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return store;
    });
    s = st!;
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u')");
    news = cat('News');
    sport = cat('Sports');
    channel('c1', 'News One', 1, news, guide: 'g1');
    channel('c2', 'News Two', 2, news, guide: 'g2');
    channel('c3', 'Sport Three', 3, sport, guide: 'g3', catchup: 2);
    channel('c4', 'Sport Four', 4, sport);
    final now = nowS();
    show('g1', now - 600, now + 3000, 'Morning Report', kind: 'news');
    show('g2', now - 600, now + 1200, 'Early Hour');
    show('g2', now + 3600, now + 7200, 'After The Gap');
    show('g3', now - 7200, now - 3600, 'Old Match', kind: 'sports');
    show('g3', now - 3600, now + 3600, 'Long Game', kind: 'sports');
    show('g3', now + 3600, now + 7200, 'Late Show');

    GoRoute page(String path, Widget w) => GoRoute(path: path, builder: (_, _) => Scaffold(body: w));
    router = GoRouter(
      initialLocation: at,
      routes: [
        page('/live', const LiveScreen()),
        page('/guide', const GuideScreen()),
        page('/channels', ListView(children: const [ChannelsSection(), DefaultPictureLine()])),
        GoRoute(path: '/matches', builder: (_, _) => const Scaffold(body: Text('matches'))),
        GoRoute(
          path: '/play',
          builder: (_, st) {
            played = st.extra;
            return const Scaffold(body: Text('playing'));
          },
        ),
      ],
    );
    played = null;
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp.router(theme: buildTheme(Color(accents[defaultAccent]!)), routerConfig: router)));
    await t.pump();
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        s.dispose();
        dir.deleteSync(recursive: true);
      });
    });
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    // A cell also takes a double click, so a single one waits out that window.
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
  }

  Future<void> menuOn(WidgetTester t, String name) async {
    await t.tap(find.text(name).first, buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
  }

  // The hole after Early Hour, on News Two's own row.
  Future<void> tapHole(WidgetTester t) async {
    final row = t.getCenter(find.text('Early Hour').last);
    final hole = find.text('Nothing listed').evaluate().firstWhere((e) {
      final at = t.getCenter(find.byElementPredicate((x) => x == e));
      return (at.dy - row.dy).abs() < 12 && at.dx > row.dx;
    });
    await t.tap(find.byElementPredicate((x) => x == hole));
    await t.pumpAndSettle();
  }

  Future<void> closePopup(WidgetTester t) async {
    await t.tapAt(const Offset(3, 3));
    await t.pumpAndSettle();
  }

  group('My groups on Live', () {
    testWidgets('a group is made, shown at the top, opened, renamed and deleted', (t) async {
      await open(t, '/live');
      expect(find.text('My groups'), findsNothing, reason: 'nothing extra until there is something to show');
      await tap(t, find.text('New group'));
      await t.enterText(find.byType(TextField).last, 'Game day');
      await tap(t, find.text('Save'));
      expect(find.text('Game day'), findsOneWidget);
      expect(find.text('My groups'), findsOneWidget);
      // Your groups sit under the lists, right above the provider's groups.
      expect(t.getTopLeft(find.text('Game day')).dy, greaterThan(t.getTopLeft(find.text('All channels')).dy));
      expect(t.getTopLeft(find.text('Game day')).dy, lessThan(t.getTopLeft(find.text('Channel groups')).dy));

      await menuOn(t, 'News One');
      await tap(t, find.text('Add to group'));
      await tap(t, find.text('Game day').last);
      await tap(t, find.text('Save'));
      await tap(t, find.text('Game day'));
      expect(find.text('1 channels'), findsOneWidget);
      expect(find.text('Sport Three'), findsNothing);

      await tap(t, find.byTooltip('Group options'));
      await tap(t, find.text('Rename'));
      await t.enterText(find.byType(TextField).last, 'Match day');
      await tap(t, find.text('Save'));
      expect(find.text('Match day'), findsOneWidget);

      await tap(t, find.byTooltip('Group options'));
      await tap(t, find.text('Delete'));
      await tap(t, find.text('Delete').last);
      expect(find.text('Match day'), findsNothing);
      expect(find.text('4 channels'), findsOneWidget, reason: 'the list on screen went, so it falls back to all');
    });

    testWidgets('a channel goes in several groups, and a tick comes back out', (t) async {
      await open(t, '/live');
      final a = s.newMyGroup('Alpha')!;
      final b = s.newMyGroup('Beta')!;
      await t.pump();
      await menuOn(t, 'Sport Four');
      await tap(t, find.text('Add to group'));
      await tap(t, find.text('Alpha').last);
      await tap(t, find.text('Beta').last);
      await tap(t, find.text('Save'));
      expect(s.groupsOf('c4'), {a, b});
      await menuOn(t, 'Sport Four');
      await tap(t, find.text('Add to group'));
      await tap(t, find.text('Alpha').last);
      await tap(t, find.text('Save'));
      expect(s.groupsOf('c4'), {b});
    });
  });

  group('Set number', () {
    Future<void> openIt(WidgetTester t, String name) async {
      await menuOn(t, name);
      await tap(t, find.text('Set number'));
    }

    testWidgets('sets a free number, and typing it reaches the channel', (t) async {
      await open(t, '/live');
      await openIt(t, 'Sport Four');
      await t.enterText(find.byType(TextField).last, '77');
      await tap(t, find.text('Save'));
      expect(s.channelRow('c4')!['number'], 77);
      await simulateKeyDownEvent(LogicalKeyboardKey.digit7);
      await simulateKeyUpEvent(LogicalKeyboardKey.digit7);
      await simulateKeyDownEvent(LogicalKeyboardKey.digit7);
      await simulateKeyUpEvent(LogicalKeyboardKey.digit7);
      await simulateKeyDownEvent(LogicalKeyboardKey.enter);
      await simulateKeyUpEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Watch'), findsOneWidget, reason: 'the channel is picked');
      expect(find.text('Sport Four'), findsNWidgets(2));
    });

    testWidgets('says who has a number before it swaps', (t) async {
      await open(t, '/live');
      await openIt(t, 'Sport Four');
      await t.enterText(find.byType(TextField).last, '2');
      await t.pump();
      expect(find.text('That is News Two now. The two channels swap numbers.'), findsOneWidget);
      await tap(t, find.text('Save'));
      expect(s.channelRow('c4')!['number'], 2);
      expect(s.channelRow('c2')!['number'], 4);
      expect(find.text('News Two is now 4'), findsOneWidget);
    });

    testWidgets('empty goes back, and a bad number is refused', (t) async {
      await open(t, '/live');
      s.setChannelNumber('c4', 9);
      await t.pump();
      await openIt(t, 'Sport Four');
      expect(find.textContaining('go back to 4'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '0');
      await tap(t, find.text('Save'));
      expect(find.text('Use a number from 1 to $maxChannelNumber.'), findsOneWidget);
      expect(s.channelRow('c4')!['number'], 9);
      await t.enterText(find.byType(TextField).last, '');
      await tap(t, find.text('Save'));
      expect(s.channelRow('c4')!['number'], 4);
    });
  });

  group('Edit channels', () {
    Future<void> editing(WidgetTester t) async {
      await open(t, '/live');
      await tap(t, find.text('Edit channels'));
    }

    testWidgets('stays out of sight until opened, and Done closes it', (t) async {
      await open(t, '/live');
      expect(find.text('Top'), findsNothing);
      await tap(t, find.text('Edit channels'));
      expect(find.text('Top'), findsOneWidget);
      await tap(t, find.text('Done'));
      expect(find.text('Top'), findsNothing);
      expect(find.text('Edit channels'), findsOneWidget);
    });

    testWidgets('tick a row, and Top, Up and Down move it', (t) async {
      await editing(t);
      await tap(t, find.text('Sport Four'));
      expect(find.text('1 ticked'), findsOneWidget);
      await tap(t, find.text('Top'));
      expect(order(const ChannelView()), ['c4', 'c1', 'c2', 'c3']);
      await tap(t, find.text('Down'));
      expect(order(const ChannelView()), ['c1', 'c4', 'c2', 'c3']);
      await tap(t, find.text('Up'));
      expect(order(const ChannelView()), ['c4', 'c1', 'c2', 'c3']);
    });

    testWidgets('buttons wait for something to act on', (t) async {
      await editing(t);
      await tap(t, find.text('Top'));
      expect(order(const ChannelView()), ['c1', 'c2', 'c3', 'c4']);
      await tap(t, find.text('News One'));
      await tap(t, find.text('News Two'));
      await tap(t, find.text('Number'));
      expect(find.text('Set number'), findsNothing, reason: 'one number, one channel');
    });

    testWidgets('Number and Add to group work from here', (t) async {
      await editing(t);
      final g = s.newMyGroup('Picks')!;
      await t.pump();
      await tap(t, find.text('News Two'));
      await tap(t, find.text('Number'));
      await t.enterText(find.byType(TextField).last, '30');
      await tap(t, find.text('Save'));
      expect(s.channelRow('c2')!['number'], 30);
      await tap(t, find.text('Add to group'));
      await tap(t, find.text('Picks').last);
      await tap(t, find.text('Save'));
      expect(s.groupsOf('c2'), {g});
    });

    testWidgets('a drag does what the buttons do', (t) async {
      await editing(t);
      final handle = find.byIcon(Icons.drag_indicator_rounded);
      expect(handle, findsNWidgets(4));
      final g = await t.startGesture(t.getCenter(handle.at(3)));
      await t.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(0, -60));
      await t.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(0, -64));
      await t.pump(const Duration(milliseconds: 300));
      await g.up();
      await t.pumpAndSettle();
      expect(order(const ChannelView()), ['c1', 'c4', 'c2', 'c3']);
    });

    testWidgets('Reset order asks, and goes back to the provider', (t) async {
      await editing(t);
      s.moveChannelsToTop(['c4'], const ChannelView());
      s.setChannelNumber('c1', 50);
      await t.pump();
      await tap(t, find.text('Reset order'));
      await tap(t, find.text('Cancel'));
      expect(s.channelRow('c1')!['number'], 50);
      await tap(t, find.text('Reset order'));
      await tap(t, find.text('Reset order').last);
      expect(order(const ChannelView()), ['c1', 'c2', 'c3', 'c4']);
      expect(s.channelRow('c1')!['number'], 1);
    });

    testWidgets('tick everything adds a whole list to a group, and moves stay off', (t) async {
      await editing(t);
      final g = s.newMyGroup('Everything')!;
      await t.pump();
      await tap(t, find.byTooltip('Tick everything in this list'));
      expect(find.text('4 ticked'), findsOneWidget);
      await tap(t, find.text('Top'));
      expect(order(const ChannelView()), ['c1', 'c2', 'c3', 'c4']);
      await tap(t, find.text('Add to group'));
      await tap(t, find.text('Everything').last);
      await tap(t, find.text('Save'));
      expect(s.channelTotal(ChannelView(myGroup: g)), 4);
    });

    testWidgets('Recently watched has no order to change, and says so', (t) async {
      await editing(t);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('c1', 5)");
      await tap(t, find.text('Recently watched'));
      expect(find.textContaining('order cannot change'), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
    });
  });

  group('Guide tools', () {
    testWidgets('the hour picker shows the whole day and goes to any hour', (t) async {
      await open(t, '/guide');
      await tap(t, find.textContaining('Time').first);
      for (final h in ['12 AM', '9 AM', '12 PM', '11 PM']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      await tap(t, find.text('9 AM'));
      final list = t.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right).last);
      // Not nine rows of an hour: today can hold a clock change.
      final day = dayStart(nowS());
      expect(list.position.pixels, (hourOf(day, 9) - day) / 3600 * 280);
    });

    testWidgets('the list picker has every group with counts, your groups first', (t) async {
      await open(t, '/guide');
      final mine = s.newMyGroup('Picks')!;
      s.setChannelGroups('c3', {mine});
      await t.pump();
      await tap(t, find.text('All channels'));
      for (final name in ['Starred', 'Recently watched', 'My groups', 'Picks', 'Channel groups', 'News', 'Sports']) {
        expect(find.text(name).evaluate().isNotEmpty, isTrue, reason: name);
      }
      expect(t.getTopLeft(find.text('Picks')).dy, lessThan(t.getTopLeft(find.text('News').last).dy));
      await tap(t, find.text('Picks'));
      expect(find.text('1 channels'), findsOneWidget);
      await tap(t, find.text('Picks'));
      await tap(t, find.text('Sports'));
      expect(find.text('2 channels'), findsOneWidget);
    });

    testWidgets('Options really filter and sort, and stay on next time', (t) async {
      await open(t, '/guide');
      expect(find.text('4 channels'), findsOneWidget);
      await tap(t, find.text('Options'));
      await tap(t, find.text('Hide channels without a guide'));
      await closePopup(t);
      expect(find.text('3 channels'), findsOneWidget);
      expect(find.text('Sport Four'), findsNothing);
      s.toggleStar('c3');
      await tap(t, find.text('Options'));
      await tap(t, find.text('Starred first'));
      await closePopup(t);
      double y(String name) => t.getTopLeft(find.text(name).first).dy;
      expect(y('Sport Three'), lessThan(y('News One')));
      expect(s.pref('guide.stars_first'), '1');
    });

    testWidgets('Colorful tints by category, Grayscale does not, and the legend names them', (t) async {
      await open(t, '/guide');
      s.setPref(guideKindsPref, '1');
      await t.pump();
      Color fill(String title) => t.widget<Card0>(find.ancestor(of: find.text(title), matching: find.byType(Card0)).first).color;
      final gray = fill('Morning Report');
      await tap(t, find.text('Style'));
      expect(find.text('Programmes stay plain. Colorful gives each category its own tint.'), findsOneWidget);
      for (final name in programmeKinds.values) {
        expect(find.text(name).evaluate().isNotEmpty, isTrue, reason: name);
      }
      await tap(t, find.text('Colorful'));
      await closePopup(t);
      expect(fill('Morning Report'), guideTints['news']!.withValues(alpha: 0.3));
      expect(fill('Long Game'), guideTints['sports']!.withValues(alpha: 0.3));
      expect(fill('Morning Report'), isNot(gray));
      expect(fill('Late Show'), gray, reason: 'no category stays plain');
    });

    testWidgets('Style says so when the guide has no categories', (t) async {
      await open(t, '/guide');
      await tap(t, find.text('Style'));
      expect(find.textContaining('has not listed any categories'), findsOneWidget);
    });

    testWidgets('the size control goes from Compact to Large and rows follow', (t) async {
      await open(t, '/guide');
      double rowH() => t.getSize(find.byType(ListView).first).height > 0 ? t.getTopLeft(find.text('News Two').first).dy - t.getTopLeft(find.text('News One').first).dy : 0;
      expect(find.text('Standard'), findsOneWidget);
      expect(rowH(), 54);
      await tap(t, find.byTooltip('Smaller rows'));
      expect(find.text('Compact'), findsOneWidget);
      expect(rowH(), 42);
      expect(t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove_rounded).first).onPressed, isNull);
      await tap(t, find.byTooltip('Larger rows'));
      await tap(t, find.byTooltip('Larger rows'));
      expect(find.text('Large'), findsOneWidget);
      expect(rowH(), 70);
      expect(t.takeException(), isNull);
    });

    testWidgets('a hole in the listings reads as empty and offers guide time', (t) async {
      await open(t, '/guide');
      expect(find.text('Nothing listed'), findsWidgets);
      await tap(t, find.text('Sport Four'));
      expect(find.text('This channel'), findsNothing, reason: 'nothing links it, so time is not the problem');
      await tap(t, find.text('News Two').first);
      await tap(t, find.text('Early Hour'));
      expect(find.text('This channel'), findsNothing);
      await tapHole(t);
      expect(find.text('Nothing listed at this time.'), findsOneWidget);
      expect(find.text('Every channel'), findsOneWidget);
      expect(find.text('This channel'), findsOneWidget);
    });

    testWidgets('one channel moves on its own from those keys', (t) async {
      await open(t, '/guide');
      await tapHole(t);
      final later = find.byTooltip('15 minutes later, this channel');
      await tap(t, later);
      await tap(t, later);
      expect(s.channelShift('c2'), 30);
      expect(s.guideShift, 0);
      expect(s.channelRow('c1')!['now_title'], 'Morning Report');
      expect(find.text('+00:30'), findsOneWidget);
    });

    testWidgets('five digit numbers fit', (t) async {
      await open(t, '/guide');
      s.setChannelNumber('c1', 28646);
      await t.pump();
      expect(find.text('28646'), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.ancestor(of: find.text('28646'), matching: find.byType(SizedBox)).first).width, 38);
    });

    testWidgets('a past programme plays from its start where the provider keeps it', (t) async {
      await open(t, '/guide');
      expect(find.byTooltip('Past programmes can be played'), findsOneWidget);
      await tap(t, find.text('Old Match'));
      expect(find.text('Play from start'), findsOneWidget);
      await tap(t, find.text('Play from start'));
      final args = played! as PlayArgs;
      expect(args.catchup!.channel, 'c3');
      expect(args.catchup!.title, 'Old Match');
      expect(args.channel, isNull);
    });

    testWidgets('on air it offers the start too, and elsewhere nothing changes', (t) async {
      await open(t, '/guide');
      await tap(t, find.text('Long Game'));
      expect(find.text('Play from start'), findsOneWidget);
      expect(find.text('Watch'), findsOneWidget);
      await tap(t, find.text('Morning Report'));
      expect(find.text('Play from start'), findsNothing);
    });
  });

  group('Channels settings', () {
    testWidgets('says what is hidden, lists it, and brings it back', (t) async {
      await open(t, '/channels');
      expect(find.text('Nothing hidden'), findsOneWidget);
      expect(t.widget<Action0>(find.widgetWithText(Action0, 'Show everything again')).onTap, isNull);
      s.hideChannel('c1');
      s.hideGroups([sport]);
      await t.pump();
      expect(find.text('1 channel, 1 group'), findsOneWidget);
      await tap(t, find.text('Review'));
      expect(find.text('News One'), findsOneWidget);
      expect(find.text('Sports'), findsOneWidget);
      await tap(t, find.text('Restore'));
      await tap(t, find.text('Done'));
      expect(s.hiddenGroups().length + s.hiddenChannelCount(), 1);
      await tap(t, find.text('Show everything again'));
      await tap(t, find.text('Show everything'));
      expect(find.text('Nothing hidden'), findsOneWidget);
      expect(s.channelTotal(const ChannelView()), 4);
    });

    testWidgets('Clean up opens from here', (t) async {
      await open(t, '/channels');
      await tap(t, find.text('Clean up'));
      expect(find.text('Tick what you never watch and hide it in one go. Everything stays restorable.'), findsOneWidget);
    });

    testWidgets('Group order moves with Top, Up and Down, and Live follows', (t) async {
      await open(t, '/channels');
      final extra = cat('Extra');
      channel('c9', 'Extra One', 9, extra);
      await tap(t, find.text('Change order'));
      expect(find.text('2 channels'), findsNWidgets(2));
      await tap(t, find.text('Top').last);
      await tap(t, find.text('Down').last);
      await tap(t, find.text('Done'));
      expect([for (final g in s.categories('live')) g['name']], ['Extra', 'News', 'Sports']);
      router.go('/live');
      await t.pumpAndSettle();
      double y(String name) => t.getTopLeft(find.text(name).first).dy;
      expect(y('Extra'), lessThan(y('News')));
    });

    testWidgets('Reset order goes back, and your groups keep to the top', (t) async {
      await open(t, '/channels');
      s.setGroupOrder([sport, news]);
      s.newMyGroup('Picks');
      s.newMyGroup('Others');
      await t.pump();
      await tap(t, find.text('Change order'));
      expect(find.text('My groups'), findsOneWidget);
      await tap(t, find.text('Up').at(1));
      await tap(t, find.text('Reset order'));
      await tap(t, find.text('Done'));
      expect([for (final g in s.categories('live')) g['name']], ['News', 'Sports']);
      // New groups start at the top, so Up on the second one puts Picks back first.
      expect([for (final g in s.myGroups()) g['name']], ['Picks', 'Others']);
    });

    testWidgets('the default picture applies until a channel has its own', (t) async {
      await open(t, '/channels');
      expect(find.byType(SettingLine), findsWidgets);
      expect(s.pictureFor('c1').shape, 'Fit');
      s.setPref(picturePref, '16:9');
      s.setPref(zoomPref, '1.25');
      expect(s.pictureFor('c1').shape, '16:9', reason: 'the Playback page sets the default too');
      expect(s.pictureFor('c1').zoom, 1.25);
      await tap(t, find.text('2.39:1'));
      expect(s.pictureFor('c1').shape, '2.39:1');
      await tap(t, find.text('Zoom 1.1x'));
      expect(s.pictureFor('c1').zoom, 1.1);
      s.savePicture('c1', const PictureChoice('Fill', 1));
      expect(s.pictureFor('c1').shape, 'Fill');
      expect(s.pictureFor('c2').zoom, 1.1);
    });
  });

  group('Multi picker', () {
    Future<void> picker(WidgetTester t, {String? near}) async {
      await open(t, '/live');
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: ChannelPicker(store: s, near: near)))));
      await t.pump();
    }

    testWidgets('has both tabs, and the near channel\'s group comes first', (t) async {
      await picker(t, near: 'c1');
      expect(find.text('Watch alongside News One'), findsOneWidget);
      expect(find.text('In this group'), findsOneWidget);
      expect(find.text('Channels'), findsOneWidget);
      expect(find.text('Sports'), findsOneWidget);
      double y(String name) => t.getTopLeft(find.text(name).first).dy;
      expect(y('News Two'), lessThan(y('All channels')));
      expect(y('All channels'), lessThan(y('Sport Three')));
      expect(find.text('News Two'), findsOneWidget, reason: 'listed once');
      await tap(t, find.text('Sports'));
      expect(find.text('No games are live right now.'), findsOneWidget);
    });

    testWidgets('each row has what is on now and next', (t) async {
      await picker(t, near: 'c1');
      expect(find.text('Early Hour'), findsOneWidget);
      expect(find.textContaining('After The Gap'), findsOneWidget);
      expect(find.textContaining('Next '), findsWidgets);
      expect(find.text('Nothing listed'), findsOneWidget, reason: 'Sport Four has no guide');
    });

    testWidgets('typing searches everything, and a number finds a set number', (t) async {
      await picker(t, near: 'c1');
      s.setChannelNumber('c4', 66);
      await t.enterText(find.byType(TextField), '66');
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.text('In this group'), findsNothing);
      expect(find.text('Sport Four'), findsOneWidget);
    });

    testWidgets('with nothing near it opens on all channels', (t) async {
      await picker(t);
      expect(find.text('In this group'), findsNothing);
      expect(find.text('Add a channel'), findsOneWidget);
      expect(find.text('News One'), findsOneWidget);
    });
  });

  group('stream diagnostics', () {
    test('hold the numbers and nothing that names a stream', () {
      const stats = StreamStats(width: 1920, height: 1080, fps: 50, codec: 'h264', audio: 'aac', hardware: 'd3d11va', bitrate: 8000000, buffered: 12.5, dropped: 2, reconnects: 1, container: 'mpegts', engine: 'mpv 0.41.0');
      final text = stats.report();
      for (final part in ['1920 x 1080', '50 fps', 'h264', 'aac', 'd3d11va', 'mpegts', 'mpv 0.41.0']) {
        expect(text, contains(part));
      }
    });

    test('drop anything that reads like an address, whatever a stream claims', () {
      const name = 'alice';
      const pass = 'hunter2';
      const stats = StreamStats(
        codec: 'http://provider.example:8080/live/$name/$pass/11.ts',
        audio: 'h264 /timeshift/$name/$pass/90/x',
        container: 'x?username=$name&password=$pass',
        hardware: '10.0.0.5',
        engine: 'list.m3u8',
      );
      final text = stats.report();
      for (final leak in [name, pass, 'provider.example', '10.0.0.5', 'm3u8']) {
        expect(text, isNot(contains(leak)), reason: leak);
      }
    });
  });

  group('picture choices', () {
    test('a damaged value is the plain picture', () {
      expect(PictureChoice.parse(null).shape, 'Fit');
      expect(PictureChoice.parse('Wobbly|9').shape, 'Fit');
      expect(PictureChoice.parse('Wobbly|9').zoom, 1);
      expect(PictureChoice.parse('4:3|1.25').zoom, 1.25);
      expect(PictureChoice.parse(zoomChoice).zoom, 1.1);
    });
  });
}

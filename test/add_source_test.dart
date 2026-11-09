import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/source_data.dart';
import 'package:vesper/core/device.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/add_source.dart';
import 'package:vesper/screens/pair_screen.dart';
import 'package:vesper/screens/source_edit.dart';
import 'package:vesper/screens/source_guide.dart';
import 'package:vesper/screens/source_page.dart';
import 'package:vesper/screens/source_sections.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';

void main() {
  late Directory dir;
  late Store s;

  Future<void> boot(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1000, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    await t.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('vad');
      s = quietStore(p.join(dir.path, 'a.db'), dir.path);
    });
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: home))));
    await t.pump();
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => s.dispose());
    });
  }

  Future<void> waitFor(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }
  }

  Future<void> check(WidgetTester t, String text) async {
    await t.tap(find.text('Check and add'));
    await t.pump();
    await waitFor(t, () => find.text(text).evaluate().isNotEmpty);
  }

  http.Client down() => MockClient((r) async => throw http.ClientException('Connection refused', r.url));

  testWidgets('one method shows at a time, and pasting comes first', (t) async {
    await boot(t, AddSourceForm(onAdded: (_) {}));
    expect(find.text('Paste a playlist link, account link or server address'), findsOneWidget);
    for (final name in ['Paste a link', 'QR code', 'Xtream login', 'MAC portal', 'Antenna tuner', 'Playlist file', 'Backup']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }

    await t.tap(find.text('Xtream login'));
    await t.pump();
    expect(find.text('Paste a playlist link, account link or server address'), findsNothing);
    expect(find.text('Server'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Portal address'), findsNothing);

    await t.tap(find.text('MAC portal'));
    await t.pump();
    expect(find.text('Server'), findsNothing);
    expect(find.text('Portal address'), findsOneWidget);
    final mac = t.widget<TextField>(find.ancestor(of: find.text('MAC address'), matching: find.byType(TextField)));
    expect(mac.obscureText, isTrue, reason: 'a MAC address is handled like a password');

    await t.tap(find.text('Antenna tuner'));
    await t.pump();
    expect(find.text('Tuner address, such as 192.168.1.50'), findsOneWidget);

    await t.tap(find.text('Backup'));
    await t.pump();
    expect(find.text('Choose a backup'), findsOneWidget);
    expect(find.textContaining('holds no sign-ins'), findsOneWidget);
  });

  testWidgets('a source can be named as it is added', (t) async {
    await boot(t, AddSourceForm(way: AddWay.signIn, onAdded: (_) {}, client: MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}), 200))));
    await t.enterText(find.ancestor(of: find.text('Server'), matching: find.byType(TextField)), 'fixture.test');
    await t.enterText(find.ancestor(of: find.text('Username'), matching: find.byType(TextField)), 'viewer');
    await t.enterText(find.ancestor(of: find.text('Password'), matching: find.byType(TextField)), 'pw');
    await t.enterText(find.ancestor(of: find.text('Name (optional)'), matching: find.byType(TextField)), '  Living room  ');
    await t.pump();
    await t.tap(find.text('Check and add'));
    await t.pump();
    await waitFor(t, () => s.sourceList().isNotEmpty);
    expect(s.sourceList().single['name'], 'Living room');
  });

  testWidgets('no name keeps the name Vesper works out', (t) async {
    await boot(t, AddSourceForm(way: AddWay.signIn, onAdded: (_) {}, client: MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}), 200))));
    await t.enterText(find.ancestor(of: find.text('Server'), matching: find.byType(TextField)), 'fixture.test');
    await t.enterText(find.ancestor(of: find.text('Username'), matching: find.byType(TextField)), 'viewer');
    await t.enterText(find.ancestor(of: find.text('Password'), matching: find.byType(TextField)), 'pw');
    await t.pump();
    await t.tap(find.text('Check and add'));
    await t.pump();
    await waitFor(t, () => s.sourceList().isNotEmpty);
    expect(s.sourceList().single['name'], 'fixture.test');
  });

  testWidgets('one press on QR code opens the code', (t) async {
    await boot(t, AddSourceForm(onAdded: (_) {}));
    await t.tap(find.text('QR code'));
    await t.pump();
    await t.pump();
    expect(find.byType(PairScreen), findsOneWidget);
  });

  testWidgets('the window stays put while you switch methods', (t) async {
    await boot(t, Builder(builder: (c) => TextButton(onPressed: () => showAddSource(c), child: const Text('Open'))));
    await t.tap(find.text('Open'));
    await t.pump(const Duration(milliseconds: 300));
    final title = t.getTopLeft(find.text('Add a source'));
    final keys = t.getTopLeft(find.text('Cancel'));
    for (final name in ['Xtream login', 'MAC portal', 'Antenna tuner', 'Playlist file', 'Backup', 'Paste a link']) {
      await t.tap(find.text(name));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.getTopLeft(find.text('Add a source')), title, reason: name);
      // Only the height: the test font is far wider than the real one, so its labels overflow the button's space.
      expect(t.getTopLeft(find.text('Cancel')).dy, keys.dy, reason: name);
    }
    await t.tap(find.text('Xtream login'));
    await t.pump();
    await t.tap(find.text('Check and add'));
    await t.pump();
    expect(find.text('Enter your server, username and password.'), findsOneWidget);
    expect(t.getTopLeft(find.text('Cancel')).dy, keys.dy, reason: 'an error stays inside the same space');
  });

  testWidgets('a window that grows keeps its top edge', (t) async {
    final tall = ValueNotifier(false);
    await boot(t, Builder(builder: (c) => TextButton(
      onPressed: () => showDialog<void>(context: c, builder: (_) => AlertDialog(title: const Text('Grows'), content: ValueListenableBuilder(valueListenable: tall, builder: (_, v, _) => SizedBox(height: v ? 400 : 80, width: 300)))),
      child: const Text('Open'),
    )));
    await t.tap(find.text('Open'));
    await t.pump(const Duration(milliseconds: 300));
    final top = t.getTopLeft(find.text('Grows'));
    tall.value = true;
    await t.pump();
    expect(t.getTopLeft(find.text('Grows')), top);
  });

  testWidgets('every method runs a check and explains a failure in plain words', (t) async {
    await boot(t, AddSourceForm(onAdded: (_) {}, client: down()));
    await t.tap(find.text('Xtream login'));
    await t.pump();
    await check(t, 'Enter your server, username and password.');
    expect(find.text('Enter your server, username and password.'), findsOneWidget);
    await t.enterText(find.ancestor(of: find.text('Server'), matching: find.byType(TextField)), 'fixture.test:8080');
    await t.enterText(find.ancestor(of: find.text('Username'), matching: find.byType(TextField)), 'viewer');
    await t.enterText(find.ancestor(of: find.text('Password'), matching: find.byType(TextField)), 'fixture-p4ss');
    await t.pump();
    await check(t, 'The server is there, but it turned the connection away on this port. Check the port number in the address.');
    expect(find.textContaining('turned the connection away'), findsOneWidget);
    expect(s.sourceList(), isEmpty, reason: 'nothing is saved unless it passes');
  });

  testWidgets('a private address that does not answer says to connect to it first', (t) async {
    await boot(t, AddSourceForm(way: AddWay.tuner, onAdded: (_) {}, client: down()));
    await t.enterText(find.byType(TextField).first, '192.168.1.50');
    await t.pump();
    await check(t, privateAddressHelp);
    expect(find.text(privateAddressHelp), findsOneWidget);
    expect(s.sourceList(), isEmpty);
  });

  testWidgets('a portal needs a real MAC address before anything is sent', (t) async {
    var asked = 0;
    await boot(t, AddSourceForm(way: AddWay.portal, onAdded: (_) {}, client: MockClient((r) async {
      asked++;
      return http.Response('{}', 200);
    })));
    await t.enterText(find.ancestor(of: find.text('Portal address'), matching: find.byType(TextField)), 'fixture.test/c/');
    await t.enterText(find.ancestor(of: find.text('MAC address'), matching: find.byType(TextField)), 'nope');
    await t.pump();
    await t.tap(find.text('Check and add'));
    await t.pump();
    expect(find.textContaining('six pairs'), findsOneWidget);
    expect(asked, 0);
  });

  testWidgets('any source can take a guide when it is added, and a login in one is refused', (t) async {
    await boot(t, AddSourceForm(way: AddWay.signIn, onAdded: (_) {}, client: MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}), 200))));
    expect(find.text('Guide link (optional)'), findsNothing, reason: 'out of sight until asked for');
    await t.tap(find.text('Add a guide'));
    await t.pump();
    expect(find.ancestor(of: find.text('Guide link (optional)'), matching: find.byType(TextField)).hitTestable(), findsOneWidget, reason: 'beside the name, with no scrolling to reach it');
    expect(find.text('Add a guide'), findsNothing, reason: 'more guides are added on the source page later');
    await t.enterText(find.ancestor(of: find.text('Server'), matching: find.byType(TextField)), 'fixture.test');
    await t.enterText(find.ancestor(of: find.text('Username'), matching: find.byType(TextField)), 'viewer');
    await t.enterText(find.ancestor(of: find.text('Password'), matching: find.byType(TextField)), 'pw');
    await t.enterText(find.ancestor(of: find.text('Guide link (optional)'), matching: find.byType(TextField)), 'http://fixture.test/xmltv.php?username=a&password=b');
    await t.pump();
    await t.tap(find.text('Check and add'));
    await t.pump();
    expect(find.textContaining('login in it'), findsOneWidget);
  });

  testWidgets('a pasted portal address is pointed at the right method', (t) async {
    await boot(t, AddSourceForm(onAdded: (_) {}));
    await t.enterText(find.byType(TextField).first, 'http://fixture.test/stalker_portal/c/');
    await t.pump();
    expect(find.textContaining('MAC portal, with its'), findsOneWidget);
  });

  group('the source page', () {
    Future<int> source(WidgetTester t, {String type = 'xtream'}) async {
      s.db.execute("INSERT INTO source (id, name, type, host, username, synced_at, refresh_hours) VALUES (5, 'My source', ?, 'http://fixture.test', 'viewer', ?, 12)", [type, nowFor()]);
      s.changed();
      await t.pump();
      return 5;
    }

    testWidgets('shows the guide section and the next refresh, and opens each editor', (t) async {
      await boot(t, Builder(builder: (c) => c.store.hasSource ? SourcePage(id: 5, onBack: () {}) : const SizedBox()));
      await source(t);
      expect(find.textContaining('Next refresh in'), findsOneWidget);
      expect(find.text('Guide'), findsOneWidget);
      expect(find.text('The guide from your provider'), findsOneWidget);
      expect(find.text('Guide time for this source'), findsOneWidget);
      expect(find.text('Connection not checked yet'), findsOneWidget);
      await t.tap(find.text('Edit sign-in'));
      await t.pumpAndSettle();
      expect(find.text('Password. Leave blank to keep it'), findsOneWidget);
      final pw = t.widget<TextField>(find.ancestor(of: find.text('Password. Leave blank to keep it'), matching: find.byType(TextField)));
      expect(pw.controller!.text, isEmpty, reason: 'a saved password is never shown');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.tap(find.text('Name and color'));
      await t.pumpAndSettle();
      expect(find.text('Color'), findsOneWidget);
    });

    testWidgets('a color and name saved in the dialog land on the source', (t) async {
      await boot(t, Builder(builder: (c) => c.store.hasSource ? SourcePage(id: 5, onBack: () {}) : const SizedBox()));
      await source(t);
      await t.runAsync(() async {});
      final r = s.sourceRow(5)!;
      await t.tap(find.text('Name and color'));
      await t.pumpAndSettle();
      await t.enterText(find.ancestor(of: find.text('Name'), matching: find.byType(TextField)), 'Family');
      await t.tap(find.byType(SourceDot).first);
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(r['name'], 'My source');
      final after = s.sourceRow(5)!;
      expect(after['name'], 'Family');
      expect(sourceMarks.containsKey(after['color']), isTrue);
    });

    testWidgets('a portal shows no MAC address, and a tuner its own wording', (t) async {
      await boot(t, Builder(builder: (c) => c.store.hasSource ? SourcePage(id: 5, onBack: () {}) : const SizedBox()));
      await source(t, type: 'portal');
      expect(find.text('MAC portal on fixture.test'), findsOneWidget);
      expect(find.text('No guide yet'), findsOneWidget);
      expect(find.text('The guide from your provider'), findsNothing);
    });

    testWidgets('choosing groups hides one and says how much is showing', (t) async {
      await boot(t, const SizedBox());
      s.db.execute("INSERT INTO source (id, name, type) VALUES (5, 'A', 'm3u')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 5, 'live', 'News'), (2, 5, 'live', 'Sports')");
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('a', 5, 'live', 1, 'A', 'A', 0), ('b', 5, 'live', 2, 'B', 'B', 0), ('c', 5, 'live', 2, 'C', 'C', 0)");
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showChooseGroups(c, 5), child: const Text('go')))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('Showing 3 of 3 channels in 2 of 2 groups.'), findsOneWidget);
      await t.tap(find.text('Sports'));
      await t.pumpAndSettle();
      expect(find.text('Showing 1 of 3 channels in 1 of 2 groups.'), findsOneWidget);
      expect(s.sql('SELECT hidden FROM category WHERE id = 2').single['hidden'], 1);
    });

    testWidgets('the guide editor refuses a login and a page that is not a guide', (t) async {
      await boot(t, const SizedBox());
      s.db.execute("INSERT INTO source (id, name, type) VALUES (5, 'A', 'm3u')");
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showGuideEditor(c, 5), child: const Text('go')))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'http://fixture.test/xmltv.php?username=a&password=b');
      await t.tap(find.text('Check and save'));
      await t.pump();
      expect(find.textContaining('login in it'), findsOneWidget);
      expect(s.guideLinks(5), isEmpty);
    });
  });

  testWidgets('a color marks the channels of a source, and nothing shows until one is chosen', (t) async {
    await boot(t, Builder(builder: (c) {
      c.store;
      return Row(children: [SourceDot.of(c, 5), const Text('row')]);
    }));
    s.db.execute("INSERT INTO source (id, name, type) VALUES (5, 'A', 'm3u')");
    s.changed();
    await t.pump();
    expect(find.byType(SourceDot), findsNothing);
    s.setSourceLook(5, name: 'A', color: 'Mint');
    await t.pump();
    expect(find.byType(SourceDot), findsOneWidget);
    expect(sourceOfItem('s5:l12'), 5);
    expect(sourceOfItem('c1'), isNull);
  });

  testWidgets('the Sources page shows each source with its icon and next refresh, and every way in', (t) async {
    await boot(t, SingleChildScrollView(child: SourcesSection((_) {})));
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    s.db.execute("INSERT INTO source (id, name, type, synced_at, refresh_hours, icon, color) VALUES (5, 'Family', 'm3u', ?, 12, 'globe', 'Mint')", [now]);
    s.changed();
    await t.pump();
    expect(find.byIcon(Icons.public_rounded), findsOneWidget);
    expect(find.textContaining('next refresh in'), findsOneWidget);
    for (final name in ['Add a source', 'Add with your phone', 'Add an antenna tuner', 'Review matches']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
  });

  for (final tv in [false, true]) {
    testWidgets('every method fits with nothing to scroll, at its tallest, ${tv ? 'on a TV' : 'on a PC'}', (t) async {
      tvMode = tv;
      addTearDown(() => tvMode = null);
      // About as wide as the welcome page's card.
      await boot(t, Center(child: SizedBox(width: 460, child: AddSourceForm(onAdded: (_) {}))));
      // A text box scrolls its own line sideways. Anything else that scrolls is a page.
      expect(find.descendant(of: find.byType(AddSourceForm), matching: find.byWidgetPredicate((w) => w is SingleChildScrollView || w is ScrollView)), findsNothing);
      final keys = t.getTopLeft(find.text('Check and add'));
      // The tallest a paste gets: a server address wants a login, and pressing on without one adds a line.
      // On a TV a box opens first, as OK on the remote does.
      if (tv) {
        await t.tap(find.byType(TextField).first, warnIfMissed: false);
        await t.pump();
        await t.pump();
      }
      await t.enterText(find.byType(TextField).first, 'http://fixture.test:8080');
      await t.pump();
      expect(find.text('Username'), findsOneWidget);
      await t.tap(find.text('Check and add'));
      await t.pump();
      expect(find.text('Enter your username and password.'), findsOneWidget);
      expect(t.getTopLeft(find.text('Check and add')), keys);
      for (final name in ['Xtream login', 'MAC portal', 'Antenna tuner', if (!tv) 'Playlist file', 'Backup']) {
        await t.tap(find.text(name));
        await t.pump();
        if (name != 'Backup') {
          await t.tap(find.text('Check and add'));
          await t.pump();
        }
        expect(t.takeException(), isNull, reason: name);
        // Every box with a name. The unnamed one is the form's unseen measure.
        final top = t.getTopLeft(find.text(name == 'Backup' ? 'Choose a backup' : 'Check and add')).dy;
        for (final box in find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText != ' ').evaluate()) {
          expect(t.getRect(find.byWidget(box.widget)).bottom, lessThan(top), reason: '$name: every box sits above the buttons, in sight');
        }
      }
    });
  }

  testWidgets('a TV leaves out what a remote can not use', (t) async {
    tvMode = true;
    addTearDown(() => tvMode = null);
    await boot(t, AddSourceForm(onAdded: (_) {}));
    expect(find.text('Playlist file'), findsNothing);
    expect(find.byTooltip('Browse for a file'), findsNothing);
    expect(find.text('Backup'), findsOneWidget, reason: 'a TV saves its backups where it can read them');
  });
}

int nowFor() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

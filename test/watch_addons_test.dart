import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/addon_client.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/highlights.dart' show openInBrowser;
import 'package:vesper/screens/watch/watch_addons.dart';
import 'package:vesper/screens/watch/watch_shell.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

// No logo, so no picture is fetched.
final _meta = {...fakeManifest}..remove('logo');
final _other = {
  'id': 'test.vesper.other',
  'version': '0.3.0',
  'name': 'Other Lists',
  'description': 'More made-up titles.',
  'types': ['movie'],
  'resources': ['catalog'],
  'catalogs': [
    {'type': 'movie', 'id': 'picks', 'name': 'Picks'},
  ],
};

// The made-up debrid key in the link, which must never reach the screen.
const _key = 'SECRETKEY123';
const _metaLink = 'https://a.example.test/$_key/manifest.json';
const _otherLink = 'https://b.example.test/manifest.json';

void main() {
  late Store store;
  late Directory dir;
  final opened = <String>[];
  final down = <String>{};

  setUp(() {
    opened.clear();
    down.clear();
    watchOpenLink = (url) async => opened.add(url);
    addonHttp = MockClient((r) async {
      if (down.contains(r.url.host)) throw const SocketException('down');
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) {
        if (r.url.host.startsWith('a.')) return _json(_meta);
        if (r.url.host.startsWith('b.')) return _json(_other);
        return http.Response('<html>not an addon</html>', 200);
      }
      return _json({'metas': []});
    });
  });
  tearDown(() {
    addonHttp = null;
    watchOpenLink = openInBrowser;
  });

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, List<String> addons = const []}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwad');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      for (final a in addons) {
        await s.addAddon(a);
      }
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch/addons',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Text('Vesper home')),
        ShellRoute(
          builder: (_, s, child) => WatchShell(path: s.uri.path, child: child),
          routes: [
            GoRoute(path: '/watch', builder: (_, _) => const Text('watch home')),
            GoRoute(path: '/watch/search', builder: (_, _) => const Text('search page')),
            GoRoute(path: '/watch/addons', builder: (_, _) => const WatchAddons()),
          ],
        ),
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await t.pump(const Duration(milliseconds: 400));
    return router;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  List<String> focusedWords() {
    final words = <String>[];
    void walk(Element e) {
      if (e.widget case Text(:final data?)) words.add(data);
      e.visitChildren(walk);
    }

    if (FocusManager.instance.primaryFocus?.context case final Element c) walk(c);
    return words;
  }

  void noKeyShown() => expect(find.textContaining(_key), findsNothing, reason: 'the link holds a key and is never shown');

  testWidgets('install from a pasted link adds a card', (t) async {
    await boot(t);
    expect(find.text('No addons yet. Paste an addon link above to add one.'), findsOneWidget);
    await t.enterText(find.byType(TextField), '  stremio://a.example.test/$_key/manifest.json ');
    await t.tap(find.text('Install'));
    await settle(t);
    expect(store.watchAddons(), hasLength(1));
    expect(find.text('Test Meta'), findsOneWidget);
    expect(find.text('v1.2.0'), findsOneWidget);
    expect(find.text('Made-up titles for tests.'), findsOneWidget);
    expect(find.text('3 lists · movie, series'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty, reason: 'the link leaves the field once it is installed');
    noKeyShown();

    await t.enterText(find.byType(TextField), _metaLink);
    await t.tap(find.text('Install'));
    await settle(t);
    expect(store.watchAddons(), hasLength(1));
    expect(find.text('That addon is already installed.'), findsOneWidget);
  });

  testWidgets('a bad link says why under the field', (t) async {
    await boot(t);
    await t.enterText(find.byType(TextField), 'hello there');
    await t.tap(find.text('Install'));
    await settle(t);
    expect(find.text(const AddonFailure(AddonProblem.notAddon).message), findsOneWidget);

    await t.enterText(find.byType(TextField), 'https://c.example.test/manifest.json');
    await t.tap(find.text('Install'));
    await settle(t);
    expect(find.text(const AddonFailure(AddonProblem.notAddon).message), findsOneWidget, reason: 'a web page is not an addon');

    down.add('a.example.test');
    await t.enterText(find.byType(TextField), _metaLink);
    await t.tap(find.text('Install'));
    await settle(t);
    expect(find.text(const AddonFailure(AddonProblem.unreachable).message), findsOneWidget);
    expect(store.watchAddons(), isEmpty);
  });

  testWidgets('remove asks first', (t) async {
    await boot(t, addons: [_metaLink]);
    await t.tap(find.byTooltip('Remove'));
    await settle(t);
    expect(find.text('Remove Test Meta?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(store.watchAddons(), hasLength(1));

    await t.tap(find.byTooltip('Remove'));
    await settle(t);
    await t.tap(find.text('Remove addon'));
    await settle(t);
    expect(store.watchAddons(), isEmpty);
    expect(find.text('Test Meta'), findsNothing);
  });

  testWidgets('reorder changes home row order', (t) async {
    await boot(t, addons: [_metaLink, _otherLink]);
    expect(t.getTopLeft(find.text('Test Meta')).dy, lessThan(t.getTopLeft(find.text('Other Lists')).dy));
    await t.tap(find.byTooltip('Move down').first);
    await settle(t);
    expect([for (final a in store.watchAddons()) a.manifest.name], ['Other Lists', 'Test Meta']);
    expect(t.getTopLeft(find.text('Other Lists')).dy, lessThan(t.getTopLeft(find.text('Test Meta')).dy));
    final rows = <String>[];
    await t.runAsync(() => store.loadHomeRows((r) => rows
      ..clear()
      ..addAll([for (final x in r) x.addonName])));
    expect(rows.first, 'Other Lists');

    await t.tap(find.byTooltip('Move up').last);
    await settle(t);
    expect([for (final a in store.watchAddons()) a.manifest.name], ['Test Meta', 'Other Lists']);
  });

  testWidgets('the switch turns an addon off and on', (t) async {
    await boot(t, addons: [_metaLink]);
    await t.tap(find.text('On'));
    await settle(t);
    expect(store.watchAddons(enabledOnly: true), isEmpty);
    expect(find.text('Off'), findsOneWidget);
    await t.tap(find.text('Off'));
    await settle(t);
    expect(store.watchAddons(enabledOnly: true), hasLength(1));
  });

  testWidgets('configure opens the addon settings page and never shows the link', (t) async {
    await boot(t, addons: [_metaLink, _otherLink]);
    expect(find.byTooltip('Configure in browser'), findsOneWidget, reason: 'only the addon that has settings');
    await t.tap(find.byTooltip('Configure in browser'));
    await settle(t);
    expect(opened, ['https://a.example.test/$_key/configure']);
    noKeyShown();
  });

  testWidgets('refresh asks the addon again and says how it went', (t) async {
    await boot(t, addons: [_metaLink]);
    await t.tap(find.byTooltip('Refresh'));
    await settle(t);
    expect(find.text('This addon is working, and its lists are up to date.'), findsOneWidget);
    down.add('a.example.test');
    await t.tap(find.byTooltip('Refresh'));
    await settle(t);
    expect(find.text(const AddonFailure(AddonProblem.unreachable).message), findsOneWidget);
    noKeyShown();
  });

  testWidgets('the addons page works with a remote alone', (t) async {
    await boot(t, tv: true, addons: [_otherLink]);
    await settle(t);
    String? at() => FocusManager.instance.primaryFocus?.debugLabel;
    Future<void> press(LogicalKeyboardKey k) async {
      await simulateKeyDownEvent(k, physicalKey: k == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null);
      await simulateKeyUpEvent(k, physicalKey: k == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null);
      await settle(t);
    }

    // Type the link: OK opens the field, Back closes it, Right reaches Install.
    expect(at(), 'tv field');
    expect(t.testTextInput.isVisible, isFalse);
    await press(LogicalKeyboardKey.select);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText(_metaLink);
    await press(LogicalKeyboardKey.goBack);
    expect(at(), 'tv field');
    await press(LogicalKeyboardKey.arrowRight);
    expect(at(), 'addon install');
    await press(LogicalKeyboardKey.select);
    await settle(t);
    expect([for (final a in store.watchAddons()) a.manifest.name], ['Other Lists', 'Test Meta']);
    final meta = store.watchAddons().last.id;
    final other = store.watchAddons().first.id;

    // Down to the first card, then across its keys.
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowLeft);
    while (at() != 'addon $other switch' && at()!.startsWith('addon $other')) {
      await press(LogicalKeyboardKey.arrowLeft);
    }
    expect(at(), 'addon $other switch');
    await press(LogicalKeyboardKey.select);
    expect(store.watchAddons(enabledOnly: true).map((a) => a.id), [meta]);
    await press(LogicalKeyboardKey.select);
    expect(store.watchAddons(enabledOnly: true), hasLength(2));

    // Move it down, and focus stays with it on the key that still works.
    await press(LogicalKeyboardKey.arrowRight);
    expect(at(), 'addon $other down', reason: 'Up does nothing on the first card, so it is passed over');
    await press(LogicalKeyboardKey.select);
    expect([for (final a in store.watchAddons()) a.id], [meta, other]);
    expect(at(), 'addon $other up', reason: 'the last card cannot go down, so focus moves to Up');

    // Remove the moved card, through the question, with OK alone.
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(at(), 'addon $other remove', reason: 'Down is passed over now, and this addon has no settings page');
    await press(LogicalKeyboardKey.select);
    expect(find.text('Remove Other Lists?'), findsOneWidget);
    for (var i = 0; i < 3 && !focusedWords().contains('Remove addon'); i++) {
      await press(LogicalKeyboardKey.arrowRight);
    }
    expect(focusedWords(), contains('Remove addon'));
    await press(LogicalKeyboardKey.select);
    expect([for (final a in store.watchAddons()) a.id], [meta]);
    expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()), reason: 'focus finds a new home');
  });
}

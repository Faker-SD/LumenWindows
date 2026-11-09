import 'dart:async';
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
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_catalog_fixture.dart';
import 'watch_fixtures.dart';

// What the filter menu tests share: Movies & Shows with made-up addons, and
// small helpers for the menus.

const hero = ValueKey('watch hero');
const menu = ValueKey('watch menu');
const typeKey = ValueKey('watch filter type');
const serviceKey = ValueKey('watch filter service');
const genreKey = ValueKey('watch filter genre');
const clearKey = ValueKey('watch filter clear');
const titleKey = ValueKey('watch grid title');
const moreKey = ValueKey('watch grid more');
const againKey = ValueKey('watch grid again');

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

// Every list answers with made-up titles named for what was asked, such as
// "series netflix 0" or "movie popular Comedy 3", 20 to a page and 3 pages long.
// Results of a search are named for the words. Nothing has a picture.
Map<String, Object?> _list(Map<String, int> codes, String type, String id, String extra) {
  final x = {
    for (final pair in extra.split('&'))
      if (pair.indexOf('=') case final at when at > 0) pair.substring(0, at): Uri.decodeComponent(pair.substring(at + 1)),
  };
  final skip = int.tryParse(x['skip'] ?? '') ?? 0;
  if (skip >= 60) return {'metas': <Object>[]};
  final words = x['search'];
  final tag = [id.replaceFirst('vc.', ''), ?x['genre'], ?words].join(' ');
  final code = codes.putIfAbsent('$type $tag ${x['service'] ?? ''}', () => codes.length + 1);
  final many = words == null ? 20 : 2;
  return {
    'metas': [
      for (var i = skip; i < skip + many; i++)
        {
          'id': 'tt${code.toString().padLeft(3, '0')}${i.toString().padLeft(4, '0')}',
          'type': type,
          'name': '$type $tag $i',
          'releaseInfo': '2024',
          'genres': [if (i.isEven) 'Comedy' else 'Drama'],
        },
    ],
  };
}

class FilterRig {
  FilterRig(this.t);
  final WidgetTester t;
  late Store store;
  late Directory _dir;

  /// Every path asked for, as sent.
  final asked = <String>[];
  final _codes = <String, int>{};

  /// While set, further pages wait for it.
  Completer<void>? hold;

  /// While true, further pages fail.
  bool failMore = false;

  // [catalog] adds an addon that calls itself Vesper Catalog, served like any
  // web addon here, so nothing reaches TMDB; [other] adds the plain test addon.
  Future<GoRouter> boot({bool tv = false, String at = '/watch', bool catalog = true, bool other = false, Size size = const Size(1600, 1300)}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      asked.add(path);
      if (path.endsWith('/manifest.json')) return _json(r.url.host.startsWith('vc.') ? catalogManifest() : fakeManifest);
      final m = RegExp(r'/catalog/([^/]+)/([^/]+?)(?:/([^/]+))?\.json$').firstMatch(path);
      if (m == null) return http.Response('missing', 404);
      if ((m[3] ?? '').contains('skip=')) {
        await hold?.future;
        if (failMore) throw const SocketException('down');
      }
      return _json(_list(_codes, Uri.decodeComponent(m[1]!), Uri.decodeComponent(m[2]!), m[3] ?? ''));
    });
    _dir = Directory.systemTemp.createTempSync('vwf');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(_dir.path, 'v.db'), _dir.path);
      if (catalog) await s.addAddon('https://vc.example.test/manifest.json');
      if (other) await s.addAddon('https://a.example.test/k/manifest.json');
      return s;
    }))!;
    asked.clear();
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: at,
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [GoRoute(path: '/home', pageBuilder: (_, s) => shellPage(s, const Text('Vesper home')))],
        ),
        watchRoutes,
      ],
    );
    addTearDown(() async {
      hold = null;
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      _dir.deleteSync(recursive: true);
      addonHttp = null;
      tvMode = null;
    });
    t.view.physicalSize = tv ? const Size(1600, 900) : size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await settle();
    return router;
  }

  /// The paths asked for, with `%7C` read back as `|` and so on.
  List<String> get askedPlain => [for (final a in asked) Uri.decodeComponent(a)];

  String pill(Key k) => t.widget<Text>(find.descendant(of: find.byKey(k), matching: find.byType(Text))).data!;
  Color? pillColor(Key k) => (t.widget<AnimatedContainer>(find.descendant(of: find.byKey(k), matching: find.byType(AnimatedContainer)).first).decoration as BoxDecoration?)?.color;
  String title() => t.widget<Text>(find.byKey(titleKey)).data!;
  Finder row(String label) => find.descendant(of: find.byKey(menu), matching: find.text(label));

  Future<void> open(Key pill) async {
    await t.tap(find.byKey(pill));
    await settle();
    expect(find.byKey(menu), findsOneWidget);
  }

  /// Presses a row of the open list, which stays open.
  Future<void> press(String label) async {
    await t.tap(row(label));
    await settle();
    expect(find.byKey(menu), findsOneWidget, reason: 'the list stays open after a pick');
  }

  Future<void> close() async {
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
    expect(find.byKey(menu), findsNothing);
  }

  /// Opens [pill]'s list, presses [labels] and closes it.
  Future<void> pick(Key pill, List<String> labels) async {
    await open(pill);
    for (final l in labels) {
      await press(l);
    }
    await close();
  }

  // A remote's Back has no key of its own on a desktop, so it rides on Escape's.
  Future<void> key(LogicalKeyboardKey k) async {
    final physical = k == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null;
    await simulateKeyDownEvent(k, physicalKey: physical);
    await simulateKeyUpEvent(k, physicalKey: physical);
    await settle();
  }

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  /// Whether focus is on a row of the open list.
  bool focusInMenu() {
    var hit = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
      hit = e.widget.key == menu;
      return !hit;
    });
    return hit;
  }

  /// Long enough for picks to rest and the grid to follow.
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/ui/watch_look.dart';

import 'watch_filter_rig.dart';
import 'watch_fixtures.dart';

void main() {
  group('Home on a PC', () {
    testWidgets('three menus sit over the banner, and nothing picked leaves Home as it was', (t) async {
      final r = FilterRig(t);
      await r.boot();
      expect(find.byKey(hero), findsOneWidget);
      expect(find.text('Trending movies'), findsOneWidget);
      expect([r.pill(typeKey), r.pill(serviceKey), r.pill(genreKey)], ['All', 'Service', 'Genre']);
      expect(find.byKey(clearKey), findsNothing);
      final banner = t.getRect(find.byKey(hero));
      final type = t.getRect(find.byKey(typeKey));
      expect(banner.contains(type.center), isTrue, reason: 'over the top of the banner');
      expect(type.top - banner.top, lessThan(60));
      expect(type.left, W0.side(t.element(find.byKey(typeKey))) + t.getTopLeft(find.byKey(const ValueKey('watch page'))).dx, reason: "at the page's side margin");
      expect(r.pillColor(serviceKey), isNot(W0.accent));
    });

    testWidgets('a menu opens under its pill with a box by each choice, and stays open as they are picked', (t) async {
      final r = FilterRig(t);
      await r.boot();
      await r.open(serviceKey);
      final list = find.byKey(menu);
      expect(t.getRect(list).top, greaterThan(t.getRect(find.byKey(serviceKey)).bottom));
      for (final s in ['Any service', 'Netflix', 'Disney+', 'Max', 'Prime Video', 'Apple TV+', 'Hulu', 'Paramount+', 'Peacock', 'Crunchyroll']) {
        expect(r.row(s), findsOneWidget, reason: s);
      }
      final check = find.descendant(of: list, matching: find.byIcon(Icons.check_rounded));
      expect(check, findsOneWidget);
      expect((t.getCenter(check).dy - t.getCenter(find.text('Any service')).dy).abs(), lessThan(4), reason: 'Any service is on while nothing is picked');
      await r.press('Netflix');
      expect(r.pill(serviceKey), 'Netflix');
      expect(r.pillColor(serviceKey), W0.accent, reason: 'a picked pill turns light');
      await r.press('Max');
      expect(r.pill(serviceKey), 'Netflix +1');
      expect(check, findsNWidgets(2));
      expect((t.getCenter(check.first).dy - t.getCenter(r.row('Netflix')).dy).abs(), lessThan(4));
      // A press outside closes it, and the picks stay.
      await t.tapAt(const Offset(1550, 1250));
      await r.settle();
      expect(list, findsNothing);
      expect(r.pill(serviceKey), 'Netflix +1');
      await r.open(serviceKey);
      await r.press('Any service');
      expect(r.pill(serviceKey), 'Service', reason: 'Any service clears the menu');
      expect(check, findsOneWidget);
      await r.close();
    });

    testWidgets('picking swaps the banner and rows for one titled grid, and Clear brings them back', (t) async {
      final r = FilterRig(t);
      await r.boot();
      await r.open(serviceKey);
      await t.tap(r.row('Netflix'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(hero), findsOneWidget, reason: 'the grid waits a moment for more picks');
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('watch grid gap')), findsWidgets, reason: 'grey cards while the first page comes');
      await r.settle();
      expect(find.byKey(menu), findsOneWidget, reason: 'the page behind changed while the list stays open');
      await r.close();
      expect(find.byKey(hero), findsNothing);
      expect(find.text('Trending movies'), findsNothing);
      expect(r.title(), 'Netflix');
      // Type All mixes movies and series, a title from each in turn.
      final first = t.getTopLeft(find.text('movie netflix 0'));
      final second = t.getTopLeft(find.text('series netflix 0'));
      expect(first.dy, second.dy);
      expect(first.dx, lessThan(second.dx));
      expect(r.asked, containsAll(['/catalog/movie/vc.netflix.json', '/catalog/series/vc.netflix.json']));

      await r.pick(typeKey, ['Series']);
      expect(r.title(), 'Netflix series');
      expect(find.text('movie netflix 0'), findsNothing);
      await r.pick(genreKey, ['Comedy']);
      expect(r.title(), 'Comedy series on Netflix');
      expect(r.asked, contains('/catalog/series/vc.netflix/genre=Comedy.json'));
      expect(find.text('series netflix Comedy 0'), findsOneWidget);

      await t.tap(find.byKey(clearKey));
      await r.settle();
      expect(find.byKey(hero), findsOneWidget);
      expect(find.byKey(titleKey), findsNothing);
      expect([r.pill(typeKey), r.pill(serviceKey), r.pill(genreKey)], ['All', 'Service', 'Genre']);
      expect(find.byKey(clearKey), findsNothing);
    });

    testWidgets('the grid pages on as it scrolls, and setting every menu back to any returns Home', (t) async {
      final r = FilterRig(t);
      await r.boot();
      await r.pick(genreKey, ['Anime']);
      await r.pick(typeKey, ['Movies']);
      expect(r.title(), 'Anime movies');
      expect(r.asked, contains('/catalog/movie/vc.anime.json'));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -2400));
      await r.settle();
      expect(r.asked, contains('/catalog/movie/vc.anime/skip=20.json'));
      await t.drag(find.byType(CustomScrollView), const Offset(0, 4000));
      await r.settle();
      await r.pick(genreKey, ['Any genre']);
      await r.pick(typeKey, ['All']);
      expect(find.byKey(hero), findsOneWidget);
    });

    testWidgets('the choice is kept while Movies & Shows is open', (t) async {
      final r = FilterRig(t);
      final router = await r.boot();
      await r.pick(typeKey, ['Series']);
      router.go('/watch/search');
      await r.settle();
      expect(r.pill(typeKey), 'All', reason: 'Search keeps its own choice');
      router.go('/watch');
      await r.settle();
      expect(r.title(), 'Series');
    });
  });

  group('Home on a TV', () {
    testWidgets('the remote reaches the menus, opens one, turns rows on with OK, and backs out', (t) async {
      final r = FilterRig(t);
      await r.boot(tv: true);
      expect(r.focused(), 'watch first poster');
      for (var i = 0; i < 4 && r.focused() != 'watch filter type'; i++) {
        await r.key(LogicalKeyboardKey.arrowUp);
      }
      expect(r.focused(), 'watch filter type', reason: 'Up from the rows reaches the menus');
      await r.key(LogicalKeyboardKey.arrowRight);
      expect(r.focused(), 'watch filter service');
      await r.key(LogicalKeyboardKey.select);
      expect(find.byKey(menu), findsOneWidget);
      await r.key(LogicalKeyboardKey.arrowDown);
      await r.key(LogicalKeyboardKey.select);
      expect(find.byKey(menu), findsOneWidget, reason: 'OK turns a row on and the list stays');
      expect(r.pill(serviceKey), 'Netflix', reason: 'Down moved from Any service to Netflix');
      expect(r.focusInMenu(), isTrue, reason: 'focus stays on the row');
      await r.key(LogicalKeyboardKey.arrowDown);
      await r.key(LogicalKeyboardKey.select);
      expect(r.pill(serviceKey), 'Netflix +1');
      await r.key(LogicalKeyboardKey.select);
      expect(r.pill(serviceKey), 'Netflix', reason: 'OK again turns it off');
      expect(r.focusInMenu(), isTrue);
      await r.key(LogicalKeyboardKey.goBack);
      expect(find.byKey(menu), findsNothing, reason: 'Back closes the list');
      expect(r.title(), 'Netflix');
      expect(r.focused(), 'watch filter service', reason: 'focus goes back to the pill');

      await r.key(LogicalKeyboardKey.arrowRight);
      expect(r.focused(), 'watch filter genre');
      await r.key(LogicalKeyboardKey.select);
      expect(find.byKey(menu), findsOneWidget);
      await r.key(LogicalKeyboardKey.arrowDown);
      await r.key(LogicalKeyboardKey.goBack);
      expect(find.byKey(menu), findsNothing, reason: 'Back closes the list');
      expect(r.pill(genreKey), 'Genre', reason: 'and moving changes nothing');
      expect(r.focused(), 'watch filter genre');

      await r.key(LogicalKeyboardKey.arrowDown);
      expect(r.focused(), isNot('watch filter genre'), reason: 'Down goes into the grid');
      expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
      expect(FocusManager.instance.primaryFocus!.context!.findAncestorWidgetOfExactType<CustomScrollView>(), isNotNull);
      for (var i = 0; i < 3 && r.focused() != 'watch filter genre'; i++) {
        await r.key(LogicalKeyboardKey.arrowUp);
      }
      await r.key(LogicalKeyboardKey.arrowRight);
      expect(find.byKey(clearKey), findsOneWidget);
      await r.key(LogicalKeyboardKey.select);
      expect(find.byKey(hero), findsOneWidget);
      expect(r.focused(), 'watch filter type', reason: 'Clear went, so focus lands on Type');
    });
  });

  group('Search', () {
    testWidgets('the menus sit centred under the bar, and a choice shows its grid in place of the picks', (t) async {
      final r = FilterRig(t);
      await r.boot(at: '/watch/search');
      final box = t.getRect(find.byKey(const ValueKey('watch search box')));
      final type = t.getRect(find.byKey(typeKey));
      final genre = t.getRect(find.byKey(genreKey));
      expect(type.top, greaterThan(box.bottom));
      expect(type.top - box.bottom, lessThan(40));
      expect(((type.left + genre.right) / 2 - box.center.dx).abs(), lessThan(2), reason: 'centred under the bar');
      expect(find.text('Browse by genre'), findsNothing);
      await r.pick(typeKey, ['Series']);
      expect(r.title(), 'Series');
      expect(find.text('series popular 0'), findsOneWidget);
      await r.pick(serviceKey, ['Netflix', 'Max']);
      expect(r.pill(serviceKey), 'Netflix +1');
      expect(r.title(), 'Netflix and Max series');
      await t.tap(find.byKey(clearKey));
      await r.settle();
      expect(find.byKey(titleKey), findsNothing);
    });

    testWidgets('while typing, Type narrows the results at once with no new search, and Genre by any of their genres', (t) async {
      final r = FilterRig(t);
      await r.boot(at: '/watch/search');
      await r.pick(serviceKey, ['Netflix']);
      await t.enterText(find.byType(TextField), 'harbour');
      await t.pump(const Duration(milliseconds: 350));
      await r.settle();
      expect(find.text('movie popular harbour 0'), findsOneWidget);
      expect(find.text('series popular harbour 0'), findsOneWidget);
      expect(find.byKey(serviceKey), findsNothing, reason: 'results carry no service');
      expect(find.byKey(titleKey), findsNothing);
      r.asked.clear();
      await r.pick(typeKey, ['Movies']);
      expect(r.asked, isEmpty, reason: 'no new request');
      expect(find.text('movie popular harbour 0'), findsOneWidget);
      expect(find.text('series popular harbour 0'), findsNothing);
      await r.open(genreKey);
      expect(r.row('Anime'), findsNothing, reason: 'results cannot tell anime apart');
      await r.press('Drama');
      expect(find.text('movie popular harbour 0'), findsNothing, reason: 'a comedy');
      expect(find.text('movie popular harbour 1'), findsOneWidget);
      await r.press('Comedy');
      expect(find.text('movie popular harbour 0'), findsOneWidget, reason: 'Drama or Comedy');
      expect(find.text('movie popular harbour 1'), findsOneWidget);
      await r.press('Comedy');
      await r.close();
      expect(r.asked, isEmpty);
      // Emptying the field brings the service back, with its grid.
      await t.enterText(find.byType(TextField), '');
      await r.settle();
      expect(r.pill(serviceKey), 'Netflix');
      expect(r.title(), 'Drama movies on Netflix');
    });
  });

  group('without Vesper Catalog', () {
    testWidgets('there is no Service menu, and each genre picked is a list of its own', (t) async {
      final r = FilterRig(t);
      await r.boot(catalog: false, other: true);
      expect(find.byKey(serviceKey), findsNothing);
      await r.open(typeKey);
      expect(r.row('Series'), findsNothing, reason: 'no series list offers a genre');
      await r.close();
      await r.pick(genreKey, ['Comedy']);
      expect(r.title(), 'Comedy');
      expect(r.asked, contains('/k/catalog/movie/top/genre=Comedy.json'));
      await r.pick(genreKey, ['Drama']);
      expect(r.title(), 'Comedy and Drama');
      expect(r.asked, contains('/k/catalog/movie/top/genre=Drama.json'));
      expect(find.text('movie top Comedy 0'), findsOneWidget);
      expect(find.text('movie top Drama 0'), findsOneWidget, reason: 'the lists are mixed');
    });

    testWidgets('with no list that offers a genre, no menu shows', (t) async {
      final r = FilterRig(t);
      await r.boot(catalog: false);
      await t.runAsync(() async {
        addonHttp = MockClient((q) async => http.Response(jsonEncode(fakeStreamManifest), 200, headers: {'content-type': 'application/json'}));
        await r.store.addAddon('https://s.example.test/manifest.json');
      });
      r.store.changed();
      await r.settle();
      expect(find.byKey(typeKey), findsNothing);
    });
  });
}

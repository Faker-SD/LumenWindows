import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'watch_filter_rig.dart';

void main() {
  group('several picks at once', () {
    testWidgets('quick picks in one menu make one request, or within it and and across menus', (t) async {
      final r = FilterRig(t);
      await r.boot();
      r.asked.clear();
      await r.open(serviceKey);
      await t.tap(r.row('Netflix'));
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(r.row('Max'));
      await r.settle();
      expect(r.pill(serviceKey), 'Netflix +1');
      expect(r.title(), 'Netflix and Max', reason: 'the page behind follows while the list is open');
      expect(r.askedPlain, containsAll(['/catalog/movie/vc.netflix/service=netflix|max.json', '/catalog/series/vc.netflix/service=netflix|max.json']));
      expect(r.asked, isNot(contains('/catalog/movie/vc.netflix.json')), reason: 'Netflix alone was never asked for');
      await r.close();

      await r.pick(genreKey, ['Comedy', 'Action']);
      expect(r.pill(genreKey), 'Comedy +1');
      expect(r.title(), 'Comedy and Action on Netflix and Max');
      expect(r.askedPlain, contains('/catalog/movie/vc.netflix/genre=Action|Comedy&service=netflix|max.json'));
      expect(r.askedPlain, contains('/catalog/series/vc.netflix/genre=Action & Adventure|Comedy&service=netflix|max.json'));

      await r.pick(typeKey, ['Movies', 'Series']);
      expect(r.pill(typeKey), 'All', reason: 'both on is all');
      await r.pick(typeKey, ['Series']);
      expect(r.pill(typeKey), 'Movies');
      expect(r.title(), 'Comedy and Action movies on Netflix and Max');
    });

    testWidgets('Escape closes the list and keeps the picks', (t) async {
      final r = FilterRig(t);
      await r.boot();
      await r.open(genreKey);
      await r.press('Drama');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle();
      expect(find.byKey(menu), findsNothing);
      expect(r.pill(genreKey), 'Drama');
      expect(r.title(), 'Drama');
    });

    testWidgets('Anime with another genre mixes the two lists in one grid', (t) async {
      final r = FilterRig(t);
      await r.boot();
      await r.pick(typeKey, ['Movies']);
      await r.pick(genreKey, ['Anime', 'Comedy']);
      expect(r.title(), 'Anime and Comedy movies');
      expect(r.asked, containsAll(['/catalog/movie/vc.anime.json', '/catalog/movie/vc.popular/genre=Comedy.json']));
      final anime = t.getTopLeft(find.text('movie anime 0'));
      final comedy = t.getTopLeft(find.text('movie popular Comedy 0'));
      expect(anime.dy, comedy.dy, reason: 'a title from each in turn');
      expect(anime.dx, lessThan(comedy.dx));
    });
  });

  group('the grid as it pages on', () {
    // A grid of popular movies. [hold] keeps its further pages waiting, [fail]
    // makes them fail, from before the first one is asked for.
    Future<FilterRig> grid(WidgetTester t, {bool hold = false, bool fail = false}) async {
      final r = FilterRig(t);
      await r.boot();
      if (hold) r.hold = Completer();
      r.failMore = fail;
      await r.pick(typeKey, ['Movies']);
      expect(find.text('movie popular 0'), findsOneWidget);
      return r;
    }

    Future<void> down(WidgetTester t, FilterRig r) async {
      await t.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await r.settle();
    }

    testWidgets('a small circle shows under the last row while the next page comes, and nothing at the end', (t) async {
      final r = await grid(t, hold: true);
      await down(t, r);
      expect(r.asked, contains('/catalog/movie/vc.popular/skip=20.json'));
      expect(find.byKey(moreKey), findsOneWidget);
      expect(find.descendant(of: find.byKey(moreKey), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      final circle = t.getRect(find.byType(CircularProgressIndicator));
      expect(circle.size, const Size(28, 28));
      expect(circle.top, greaterThan(t.getRect(find.text('movie popular 19')).bottom), reason: 'under the last row');
      expect(find.ancestor(of: find.byType(CircularProgressIndicator), matching: find.byType(ExcludeFocus)), findsWidgets, reason: 'it never takes focus');
      r.hold!.complete();
      r.hold = null;
      await r.settle();
      expect(find.text('movie popular 20'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await down(t, r);
      }
      expect(r.asked, contains('/catalog/movie/vc.popular/skip=60.json'));
      expect(find.text('movie popular 59'), findsOneWidget);
      expect(find.byKey(moreKey), findsNothing, reason: 'the list has ended');
      expect(find.byKey(againKey), findsNothing);
    });

    testWidgets('with less motion, a quiet line stands in for the circle', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final r = await grid(t, hold: true);
      await down(t, r);
      expect(find.descendant(of: find.byKey(moreKey), matching: find.text('Loading more titles')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      r.hold!.complete();
      await r.settle();
    });

    testWidgets('a further page that fails says so in one line, and Try again asks again', (t) async {
      final r = await grid(t, fail: true);
      await down(t, r);
      expect(find.byKey(moreKey), findsNothing);
      expect(find.byKey(againKey), findsOneWidget);
      expect(find.text("More titles couldn't load. Check the internet connection."), findsOneWidget);
      expect(find.text('movie popular 19'), findsOneWidget, reason: 'the titles above stay');
      final tries = r.asked.where((a) => a.endsWith('skip=20.json')).length;
      await down(t, r);
      expect(r.asked.where((a) => a.endsWith('skip=20.json')).length, tries, reason: 'it does not keep asking on its own');
      r.failMore = false;
      await t.tap(find.text('Try again'));
      await r.settle();
      expect(find.byKey(againKey), findsNothing);
      expect(find.text('movie popular 20'), findsOneWidget);
    });
  });
}

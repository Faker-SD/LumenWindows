import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';
import 'package:vesper/core/addons/watch_filter.dart';
import 'package:vesper/core/addons/watch_holidays.dart';

import 'watch_catalog_fixture.dart';
import 'watch_filter_rig.dart';

// Holiday and Year, beside Type, Service and Genre (the owner, 2026-12-26).

void main() {
  test('the next holiday comes first, and one just past counts for two weeks', () {
    expect(watchHolidaysFrom(DateTime(2026, 12, 26)).first.id, 'christmas');
    expect(watchHolidaysFrom(DateTime(2027, 1, 1)).first.id, 'newyear');
    expect(watchHolidaysFrom(DateTime(2027, 1, 20)).first.id, 'valentine');
    expect(watchHolidaysFrom(DateTime(2026, 10, 1)).first.id, 'halloween');
  });

  test('years go back to 2000, then by decade', () {
    final y = watchYears(DateTime(2026, 12, 26));
    expect(y.first, '2026');
    expect(y, containsAllInOrder(['2000', '1990s', '1920s']));
    expect(watchYearFits('2019–2023', '2019'), isTrue);
    expect(watchYearFits('1994', '1990s'), isTrue);
    expect(watchYearFits('2004', '1990s'), isFalse);
    expect(watchYearFits(null, '2019'), isFalse);
    expect(watchYearFits(null, ''), isTrue);
  });

  test('both narrow with the other menus, and say so', () {
    final vc = WatchFilterPlan.of([(7, AddonManifest.parse(catalogManifest())!)]);
    const f = WatchFilter(types: {'movie'}, services: {'netflix'}, genres: {'Comedy'}, holidays: {'christmas'}, year: '1990s');
    expect(vc.sources(f).single.path(0), 'catalog/movie/vc.netflix/genre=Comedy&holiday=christmas&year=1990s.json');
    expect(vc.title(f), 'Christmas: Comedy movies on Netflix, 1990s');
    expect(vc.title(const WatchFilter(holidays: {'christmas'})), 'Christmas');
    expect(vc.title(const WatchFilter(types: {'movie'}, year: '2019')), 'Movies, 2019');
    expect(vc.title(const WatchFilter(year: '2019')), '2019');
  });

  test('TMDB is asked by the keyword it gave and by the dates of the year', () async {
    forgetCatalogMemory();
    final asked = <Uri>[];
    final c = VesperCatalogClient(
      'k' * 32,
      client: MockClient((r) async {
        asked.add(r.url);
        final body = r.url.path.endsWith('/search/keyword')
            ? {
                'results': [
                  {'id': 1, 'name': 'christmas tree'},
                  {'id': 207317, 'name': 'christmas'},
                ],
              }
            : r.url.path.contains('/genre/')
            ? {'genres': <Object>[]}
            : {'results': <Object>[]};
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      }),
    );
    await c.fetchText('catalog/series/vc.popular/holiday=christmas&year=1990s.json');
    final q = asked.singleWhere((u) => u.path.endsWith('/discover/tv')).queryParameters;
    expect(q['with_keywords'], '207317');
    expect(q['first_air_date.gte'], '1990-01-01');
    expect(q['first_air_date.lte'], '1999-12-31');
    forgetCatalogMemory();
  });

  testWidgets('Holiday and Year open under their pills and narrow the grid', (t) async {
    final r = FilterRig(t);
    await r.boot(at: '/watch/search');
    const holiday = ValueKey('watch filter holiday'), year = ValueKey('watch filter year');
    await r.pick(holiday, ['Halloween']);
    expect(r.pill(holiday), 'Halloween');
    await r.open(year);
    await t.tap(r.row('${DateTime.now().year}'));
    await r.settle();
    expect(find.byKey(menu), findsNothing, reason: 'one year, so the list closes on it');
    expect(r.pill(year), '${DateTime.now().year}');
    expect(r.title(), 'Halloween, ${DateTime.now().year}');
    expect(r.askedPlain.where((a) => a.contains('holiday=halloween&year=${DateTime.now().year}')), isNotEmpty);
    await t.tap(find.byKey(clearKey));
    await r.settle();
    expect(find.byKey(titleKey), findsNothing);
  });

  testWidgets("a click on the banner's marks goes to that title", (t) async {
    final r = FilterRig(t);
    await r.boot();
    bool on(int i) => t.widget<AnimatedContainer>(find.descendant(of: find.byKey(ValueKey('hero dot $i')), matching: find.byType(AnimatedContainer))).constraints!.maxWidth > 20;
    expect(on(0), isTrue);
    await t.tap(find.byKey(const ValueKey('hero dot 3')));
    await r.settle();
    expect(on(3), isTrue);
    expect(on(0), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sources/titles.dart';

String key(String raw, {String kind = 'movie', int? year}) => readTitle(raw, kind: kind, year: year).key;
String label(String raw, {String kind = 'movie'}) => readTitle(raw, kind: kind).label;

void same(List<String> names, {String kind = 'movie'}) {
  final keys = {for (final n in names) n: key(n, kind: kind)};
  expect(keys.values.toSet(), hasLength(1), reason: '$keys');
}

void apart(String a, String b, {String kind = 'movie'}) => expect(key(a, kind: kind), isNot(key(b, kind: kind)), reason: '$a / $b');

void main() {
  group('copies of one film share a key', () {
    test('prefixes, tags and years in every usual place', () {
      same([
        'Dune (2021)',
        'EN - Dune (2021)',
        'EN| Dune (2021)',
        '|EN| Dune (2021)',
        '[EN] Dune (2021)',
        'EN: Dune (2021)',
        '4K - Dune (2021)',
        '4K-DE: Dune (2021)',
        'NF - Dune (2021)',
        'NETFLIX | Dune (2021)',
        'AMZ - Dune (2021)',
        'MULTI-SUB | Dune (2021)',
        'AS-S - Dune (2021)',
        'AR-SUBS - Dune (2021)',
        'Dune (2021) 4K',
        'Dune (2021) [4K HDR]',
        'Dune (2021) (MULTI-SUBS)',
        'Dune [2021] FHD',
        'Dune 2021 1080p',
        'Dune - 2021',
        'Dune.2021.1080p.WEB-DL.x265-GROUP',
        'Dune (2021) ᵁᴴᴰ ³⁸⁴⁰ᵖ',
        '|EN| 4K | Dune (2021) HDR10 HEVC',
        'Dune (2021) Dolby Vision',
        'Dune (2021) [Extended Cut]',
      ]);
    });

    test('small differences in how a name is typed', () {
      same(['Fast & Furious (2009)', 'Fast and Furious (2009)']);
      same(["Look Who's Talking (1989)", 'Look Who’s Talking (1989)', 'Look Whos Talking (1989)']);
      same(['Amélie (2001)', 'Amelie (2001)', 'AMELIE (2001)']);
      same(['Matrix, The (1999)', 'The Matrix (1999)']);
      same(['Alien³ (1992)', 'Alien 3 (1992)']);
    });

    test('a language name after the title is a tag only when it is set off', () {
      same(['Dune (2021) - GERMAN', 'Dune (2021) (German)', 'Dune (2021) GERMAN', 'DE - Dune (2021)']);
    });

    test('the name left over reads well', () {
      expect(label('EN - Dune (2021) 4K'), 'Dune');
      expect(label('The.Matrix.1999.1080p.BluRay'), 'The Matrix');
      expect(label('Matrix, The (1999)'), 'The Matrix');
      expect(label('|FR| 4K | Le Samouraï [1967]'), 'Le Samouraï');
    });
  });

  group('different titles stay apart', () {
    test('the same name in different years', () {
      apart('Dune (1984)', 'Dune (2021)');
      apart('The Thing (1982)', 'The Thing (2011)');
      apart('EN - Dune (1984) 4K', 'FR - Dune (2021) 4K');
    });

    test('names that end in a number or a year', () {
      expect(readTitle('Blade Runner 2049').label, 'Blade Runner 2049');
      expect(readTitle('Blade Runner 2049').year, isNull);
      expect(readTitle('Space 1999').label, 'Space 1999');
      expect(readTitle('Wonder Woman 1984 (2020)').label, 'Wonder Woman 1984');
      expect(readTitle('Wonder Woman 1984 (2020)').year, 2020);
      apart('Wonder Woman (2017)', 'Wonder Woman 1984 (2020)');
      apart('Rocky (1976)', 'Rocky II (1979)');
      apart('Toy Story 2 (1999)', 'Toy Story 3 (2010)');
    });

    test('names that are nothing but a number', () {
      expect(readTitle('1917 (2019)').label, '1917');
      expect(readTitle('1917 (2019)').year, 2019);
      expect(readTitle('2012').label, '2012');
      expect(readTitle('2012').year, isNull);
      apart('2012 (2009)', '1917 (2019)');
    });

    test('words a tag list could eat', () {
      expect(label('Cam (2018)'), 'Cam');
      expect(label('The Good German (2006)'), 'The Good German');
      expect(label('The Italian Job (2003)'), 'The Italian Job');
      expect(label('THE GOOD GERMAN (2006)'), 'THE GOOD GERMAN');
      expect(label('Dual (2022)'), 'Dual');
      expect(label("Charlotte's Web (2006)"), "Charlotte's Web");
      expect(label('Atmos'), 'Atmos');
      expect(label('HD'), 'HD');
      expect(label('The French Connection (1971)'), 'The French Connection');
    });

    test('colons and short names that look like provider marks', () {
      expect(label('NCIS: New York'), 'NCIS: New York');
      expect(label('NCIS: Los Angeles'), 'NCIS: Los Angeles');
      expect(label('CSI: Miami'), 'CSI: Miami');
      expect(label('FBI: Most Wanted'), 'FBI: Most Wanted');
      expect(label('IT: Chapter Two (2019)'), 'IT: Chapter Two');
      expect(label('NO: Time to Die'), 'NO: Time to Die');
      expect(label('Alien: Romulus (2024)'), 'Alien: Romulus');
      expect(label('X-Men: Apocalypse (2016)'), 'X-Men: Apocalypse');
      expect(label('M - Eine Stadt sucht einen Mörder (1931)'), 'M - Eine Stadt sucht einen Mörder');
      apart('NCIS: New York', 'New York');
      apart('NCIS: Los Angeles', 'NCIS: New York');
    });

    test('a language mark does not eat a title that matches it', () {
      expect(label('US - Us (2019)'), 'Us');
      expect(label('IT - It (2017)'), 'It');
    });

    test('brackets that belong to the name', () {
      expect(label('(500) Days of Summer (2009)'), '(500) Days of Summer');
      expect(label('[REC] (2007)'), '[REC]');
      expect(label('[REC] 2 (2009)'), '[REC] 2');
      same(['(500) Days of Summer (2009)', 'EN - (500) Days of Summer (2009) 4K']);
      apart('Monsters (Inc)', 'Monsters');
    });

    test('dotted short names are not release names', () {
      expect(label('E.T.'), 'E.T.');
      expect(label('S.W.A.T.'), 'S.W.A.T.');
      expect(label('M*A*S*H'), 'M*A*S*H');
    });

    test('series from two countries', () {
      apart('The Office (US)', 'The Office (UK)', kind: 'series');
      apart('US - The Office', 'UK - The Office', kind: 'series');
      same(['US - The Office', 'The Office (US)'], kind: 'series');
      same(['USA - The Office', 'The Office (US)'], kind: 'series');
      same(['EN - The Office (US)', 'The Office (US) 4K'], kind: 'series');
      apart('House of Cards (UK)', 'House of Cards (US)', kind: 'series');
    });

    test('a name with nothing readable joins nothing', () {
      apart('???', '!!!');
      apart('+', '-');
    });

    test('scripts other than Latin keep their letters', () {
      same(['AR - حتما يوما ما (2021)', 'حتما يوما ما (2021) 4K']);
      apart('حتما يوما ما (2021)', 'ما بعد (2021)');
      same(['חתונה (2019)', 'EN - חתונה (2019)']);
    });
  });

  group('what a copy is', () {
    test('quality from the name, then from the group', () {
      expect(readTitle('Dune (2021) 4K').quality, 'uhd');
      expect(readTitle('Dune (2021) ᵁᴴᴰ').quality, 'uhd');
      expect(readTitle('Dune (2021) 1080p').quality, 'fhd');
      expect(readTitle('Dune (2021) 720p').quality, 'hd');
      expect(readTitle('Dune (2021) SD').quality, 'sd');
      expect(readTitle('Dune (2021)').quality, isNull);
      expect(readTitle('Dune (2021)', group: 'TOP MOVIES ⁴ᴷ ³⁸⁴⁰ᵖ').quality, 'uhd');
      expect(readTitle('Dune (2021) 720p', group: 'TOP MOVIES 4K').quality, 'hd');
    });

    test('a number in the title is not a quality', () {
      expect(readTitle('Project 1080 (2020)').quality, isNull);
      expect(readTitle('The HD Story (2020)').quality, isNull);
    });

    test('HDR only when something says so', () {
      expect(readTitle('Dune (2021) 4K HDR').hdr, isTrue);
      expect(readTitle('Dune (2021) HDR10+').hdr, isTrue);
      expect(readTitle('Dune (2021) Dolby Vision').hdr, isTrue);
      expect(readTitle('Dune (2021) 4K').hdr, isFalse);
      expect(readTitle('Dune (2021) 4K', group: 'MOVIES DOLBY VISION').hdr, isTrue);
      expect(readTitle('Dune (2021)', group: 'HDRIP').hdr, isFalse);
    });

    test('language from a mark, then from the group', () {
      expect(readTitle('FR - Dune (2021)').lang, 'fr');
      expect(readTitle('Dune (2021) [ITA]').lang, 'it');
      expect(readTitle('Dune (2021) (German)').lang, 'de');
      expect(readTitle('Dune (2021) MULTI-SUBS').lang, 'multi');
      expect(readTitle('Dune (2021)').lang, isNull);
      expect(readTitle('Dune (2021)', group: 'EN | Movies').lang, 'en');
      expect(readTitle('Dune (2021)', group: 'ARABIC MOVIES').lang, 'ar');
      expect(readTitle('Dune (2021)', group: 'ASIA MOVIES (MULTI-SUBS)').lang, 'multi');
      expect(readTitle('Dune (2021)', group: 'NETFLIX MOVIES').lang, isNull);
      expect(readTitle('NF - Dune (2021)').lang, isNull);
    });

    test('a year the provider sends fills a gap', () {
      expect(readTitle('Dune', year: 2021).key, readTitle('Dune (2021)').key);
      expect(readTitle('Dune 2021', year: 2021).key, readTitle('Dune (2021)').key);
      expect(readTitle('Dune (1984)', year: 2021).year, 1984);
    });

    test('a key gives back its parts', () {
      expect(keyYear(key('Dune (2021)')), 2021);
      expect(keyYear(key('Dune')), isNull);
      expect(keyBase(key('Dune (2021)')), 'dune');
      expect(trailingYear('devorador 2026'), ('devorador', 2026));
      expect(trailingYear('2012'), isNull);
      expect(trailingYear('dune'), isNull);
    });
  });
}

/// Sagas, pure, the same on the phone, the PC and the TV (SagaRules.java): a family of films and series in the order
/// they came out, or in the story's own, and how far along you are. The list itself is one file, sagas.json
/// (tools/dev/sagas.py writes it).
library;

import 'calendar.dart';

/// A stop on the way: a film, a whole series ([season] null) or one of its seasons.
class SagaTitle {
  final String key, id, type, name;
  final int year;
  final int? season;
  const SagaTitle(this.key, this.id, this.type, this.name, this.year, this.season);
  bool get film => type == 'movie';

  /// "2011", "Season 3 · 2010".
  String get line => season == null ? '$year' : 'Season $season · $year';
  String get poster => 'https://images.metahub.space/poster/medium/$id/img';
  String get wide => 'https://images.metahub.space/background/medium/$id/img';
}

class SagaChapter {
  final String name;
  final List<SagaTitle> titles;
  const SagaChapter(this.name, this.titles);

  /// "2008 – 2012", or the one year.
  String get years {
    final l = [for (final t in titles) t.year]..sort();
    return l.first == l.last ? '${l.first}' : '${l.first} – ${l.last}';
  }
}

class SagaRoute {
  final String name;
  final List<SagaChapter> chapters;
  const SagaRoute(this.name, this.chapters);
  List<SagaTitle> get titles => [for (final c in chapters) ...c.titles];
}

class Saga {
  final String id, name, picture;
  final int color;
  final List<SagaRoute> routes;

  /// "Superheroes", "Horror": where it is among all of them.
  final String group;
  const Saga(this.id, this.name, this.picture, this.color, this.routes, [this.group = '']);
  List<SagaTitle> get titles => routes.first.titles;
  String get wide => 'https://images.metahub.space/background/medium/$picture/img';

  /// Its series, each once: what has to be asked of them is which episodes each season has.
  Set<String> get series => {for (final t in titles) if (!t.film) t.id};
}

List<Saga> readSagas(Object? j) {
  final out = <Saga>[];
  for (final s in j is List ? j : const []) {
    if (s is! Map || s['titles'] is! Map || s['routes'] is! List) continue;
    final t = <String, SagaTitle>{
      for (final e in (s['titles'] as Map).entries)
        '${e.key}': SagaTitle('${e.key}', '${e.value['id']}', '${e.value['type']}', '${e.value['name']}', (e.value['year'] as num).toInt(), (e.value['season'] as num?)?.toInt()),
    };
    out.add(Saga('${s['id']}', '${s['name']}', '${s['picture']}', 0xFF000000 | int.parse('${s['color']}', radix: 16), [
      for (final r in s['routes'] as List)
        SagaRoute('${r['name']}', [
          for (final c in r['chapters'] as List) SagaChapter('${c['name']}', [for (final k in c['titles'] as List) if (t[k] != null) t[k]!]),
        ]),
    ], '${s['group'] ?? ''}'));
  }
  return out;
}

/// Those begun and not seen whole first, then the rest in the list's order: the [most] a row has.
List<Saga> rowSagas(List<Saga> all, bool Function(Saga s) begun, int most) {
  final on = <Saga>[], rest = <Saga>[];
  for (final s in all) {
    (begun(s) ? on : rest).add(s);
  }
  return [...on, ...rest].take(most).toList();
}

/// The series and the seasons something was watched of, from the ids of the episodes seen: "tt0108778", "tt0108778:8".
Set<String> seasonsSeen(Iterable<String> episodes) {
  final out = <String>{};
  for (final e in episodes) {
    final m = RegExp(r'^(.+):(\d+):\d+$').firstMatch(e);
    if (m != null) out.addAll([m[1]!, '${m[1]}:${int.parse(m[2]!)}']);
  }
  return out;
}

/// Begun and not seen whole: one of its titles seen, or an episode of one. Told from the episode itself, whether or not
/// this device knows how many its season has (the owner, 2027-01-01: Friends was begun on the TV and not on the phone).
bool sagaBegun(Saga s, (int, int) count, Set<String> seasons) {
  final (seen, of) = count;
  if (of == 0 || seen >= of) return false;
  return seen > 0 || s.titles.any((t) => !t.film && seasons.contains(t.season == null ? t.id : '${t.id}:${t.season}'));
}

/// The kinds there are, in the list's order.
List<String> sagaGroups(List<Saga> all) {
  const first = ['Superheroes', 'Anime', 'Action', 'Sci-fi and fantasy', 'Horror', 'Family', 'Comedy and romance', 'Series'];
  final has = {for (final s in all) if (s.group.isNotEmpty) s.group};
  return [...first.where(has.contains), ...has.where((g) => !first.contains(g))];
}

/// A series' episodes out by [today], by season, the specials aside: {1: [ids in order]}.
Map<int, List<String>> seasonsOut(Iterable<AirEp> eps, DateTime today) {
  final l = [
    for (final e in eps)
      if (e.season > 0 && e.episode > 0)
        // one with no date at all is taken as out: some add-ons give none
        if (airDay(e.released) case final d when d == null ? e.released.isEmpty : daysTo(d, today) <= 0) e,
  ]..sort((a, b) => a.season != b.season ? a.season - b.season : a.episode - b.episode);
  final out = <int, List<String>>{};
  for (final e in l) {
    (out[e.season] ??= []).add(e.id);
  }
  return out;
}

/// The episodes of a stop: its season's, or all of them.
List<String> episodesOf(SagaTitle t, Map<int, List<String>>? out) => out == null
    ? const []
    : t.season == null
        ? [for (final l in out.values) ...l]
        : out[t.season] ?? const [];

/// How far through a stop, 0 to 1. A film is seen or not ([part]: how far it was left); a season by its episodes, all
/// of it once its last one is seen.
double stopDone(SagaTitle t, {required bool Function(String id) seen, Map<int, List<String>>? out, double part = 0}) {
  if (t.film) return seen(t.id) ? 1 : part.clamp(0.0, 0.99);
  final l = episodesOf(t, out);
  if (l.isEmpty) return 0;
  if (seen(l.last)) return 1;
  return (l.where(seen).length / l.length).clamp(0.0, 0.99);
}

/// The next stop on [r]: the first not seen; null once it's all seen.
SagaTitle? nextStop(SagaRoute r, double Function(SagaTitle t) done) {
  for (final t in r.titles) {
    if (done(t) < 1) return t;
  }
  return null;
}

/// Whether what an add-on says of an id is the title meant: the same year, give or take one, or a word of its name.
/// A number that turned out to be something else isn't shown.
bool sameTitle(SagaTitle t, String name, String year) {
  final y = int.tryParse(RegExp(r'\d{4}').stringMatch(year) ?? '');
  // a season's year is its own, the series' is when it began
  if (y == null || (y - t.year).abs() <= 1 || (!t.film && y <= t.year)) return true;
  Set<String> words(String s) => {for (final w in s.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) if (w.length > 3) w};
  return words(name).intersection(words(t.name)).isNotEmpty;
}

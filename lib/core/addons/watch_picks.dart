// Picks for Movies & Shows' Search page, worked out on the device from what a
// person watched, started and saved. Pure functions: no Store, no Flutter, so a
// large set can run on another isolate.

import 'dart:isolate';
import 'dart:math' as math;

import 'stremio.dart';
import 'watch_rows.dart';

/// What a person did with a title, from strongest to weakest sign of taste.
enum PickEngagement { finished, half, saved, started }

/// How much each [PickEngagement] counts.
const pickWeights = {PickEngagement.finished: 1.0, PickEngagement.half: 0.7, PickEngagement.saved: 0.5, PickEngagement.started: 0.3};

/// A title counts half as much after this long.
const pickHalfLife = Duration(days: 14);

// The small terms added to genre fit. Fit runs from 0 to 1.
const _popWeight = 0.15;
const _freshWeight = 0.1;
const _searchWeight = 0.1;
// A place this far down a row, or lower, adds nothing for popularity.
const _popDepth = 40;
// A year this many years back, or older, adds nothing for freshness.
const _freshYears = 15;
// No more than this many picks in a row share a main genre.
const _sameRun = 3;

/// One title a person watched, started or saved, and when.
class PickSignal {
  const PickSignal({required this.title, required this.at, required this.engagement});

  /// Its genres are filled in when they are known.
  final MetaPreview title;

  /// Milliseconds since 1970.
  final int at;
  final PickEngagement engagement;
}

/// A catalog's genre options, for the genre chips.
typedef GenreSource = ({int addonId, String type, String catalogId, List<String> options});

/// Everything the picks are worked out from.
class PickInput {
  const PickInput({required this.nowMs, this.signals = const [], this.rows = const [], this.searches = const [], this.genres = const []});
  final int nowMs;
  final List<PickSignal> signals;

  /// The titles of each Home row, in order.
  final List<List<MetaPreview>> rows;

  /// Recent searches, newest first.
  final List<String> searches;
  final List<GenreSource> genres;
}

/// "Because you watched X": titles like [seed].
class BecauseRow {
  const BecauseRow(this.seed, this.items, {this.saved = false});
  final MetaPreview seed;
  final List<MetaPreview> items;

  /// The seed was only saved, not watched.
  final bool saved;
}

/// One genre chip and the list it opens.
class GenreLink {
  const GenreLink({required this.genre, required this.addonId, required this.type, required this.catalogId});
  final String genre;
  final int addonId;
  final String type;
  final String catalogId;

  String get path => '/watch/all/$addonId/${Uri.encodeComponent(type)}/${Uri.encodeComponent(catalogId)}?genre=${Uri.encodeQueryComponent(genre)}';
}

class WatchPicks {
  const WatchPicks({this.top = const [], this.personal = false, this.because = const [], this.genres = const []});
  final List<MetaPreview> top;

  /// False when nothing is known of the person's taste yet, so [top] is just
  /// what is popular and must not be called personal.
  final bool personal;
  final List<BecauseRow> because;
  final List<GenreLink> genres;

  static const none = WatchPicks();
}

/// One title that could be picked: its best place in any row, and every genre
/// any row gave it.
class PickCandidate {
  PickCandidate(this.title, this.place, this.order) : genres = [...title.genres];
  final MetaPreview title;
  int place;

  /// Its first appearance, to break ties the same way every time.
  final int order;
  final List<String> genres;
  String? get main => genres.isEmpty ? null : genreKey(genres.first);
}

const _aliases = {'scifi': 'sciencefiction', 'sf': 'sciencefiction', 'scifiandfantasy': 'sciencefiction', 'kids': 'family', 'children': 'family', 'tvmovie': 'movie', 'romcom': 'romance'};

/// One spelling for a genre, so "Sci-Fi" and "Science Fiction" are the same.
String genreKey(String g) {
  final k = g.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp('[^a-z0-9]'), '');
  return _aliases[k] ?? k;
}

/// Genre weights from [signals]: each title's [pickWeights] value, halved for
/// every [pickHalfLife] since, added to each of its genres.
Map<String, double> tasteOf(List<PickSignal> signals, int nowMs) {
  final out = <String, double>{};
  for (final s in signals) {
    final days = math.max(0, nowMs - s.at) / Duration.millisecondsPerDay;
    final w = pickWeights[s.engagement]! * math.pow(0.5, days / pickHalfLife.inDays);
    for (final g in {for (final g in s.title.genres) genreKey(g)}) {
      if (g.isEmpty) continue;
      out[g] = (out[g] ?? 0) + w;
    }
  }
  return out;
}

/// How well [genres] fit [taste], from 0 to 1: the cosine between them.
double genreAffinity(List<String> genres, Map<String, double> taste) {
  final keys = {for (final g in genres) genreKey(g)}..remove('');
  if (keys.isEmpty || taste.isEmpty) return 0;
  var dot = 0.0;
  for (final k in keys) {
    dot += taste[k] ?? 0;
  }
  if (dot == 0) return 0;
  var norm = 0.0;
  for (final v in taste.values) {
    norm += v * v;
  }
  return dot / (math.sqrt(norm) * math.sqrt(keys.length));
}

/// Every title in [rows] once, by id, with its best place and all its genres.
List<PickCandidate> pickCandidates(List<List<MetaPreview>> rows) {
  final by = <String, PickCandidate>{};
  for (final row in rows) {
    for (final (i, m) in row.indexed) {
      final had = by[m.id];
      if (had == null) {
        by[m.id] = PickCandidate(m, i, by.length);
        continue;
      }
      had.place = math.min(had.place, i);
      final keys = {for (final g in had.genres) genreKey(g)};
      for (final g in m.genres) {
        if (keys.add(genreKey(g))) had.genres.add(g);
      }
    }
  }
  return [...by.values];
}

// The newest year in "2024-2026" or "2025", or null.
int? _year(String? info) {
  if (info == null) return null;
  final ys = [for (final m in RegExp(r'(?:19|20)\d\d').allMatches(info)) int.parse(m.group(0)!)];
  return ys.isEmpty ? null : ys.reduce(math.max);
}

double _pop(PickCandidate c) => _popWeight * (1 - math.min(c.place, _popDepth) / _popDepth);

double _fresh(PickCandidate c, int nowYear) {
  final y = _year(c.title.releaseInfo);
  if (y == null) return 0;
  return _freshWeight * (1 - (nowYear - y) / _freshYears).clamp(0.0, 1.0);
}

bool _named(PickCandidate c, List<String> words) {
  final name = c.title.name.toLowerCase();
  return words.any((w) => w.length >= 3 && name.contains(w));
}

/// [scored] best first, re-ranked so no more than three in a row share a main
/// genre: past a run, the best title of another genre goes next.
List<PickCandidate> diversify(List<PickCandidate> scored, {int take = 20}) {
  final pool = [...scored];
  final out = <PickCandidate>[];
  while (pool.isNotEmpty && out.length < take) {
    var at = 0;
    if (out.length >= _sameRun) {
      final last = out.sublist(out.length - _sameRun).map((c) => c.main).toSet();
      final run = last.length == 1 ? last.first : null;
      if (run != null) {
        final other = pool.indexWhere((c) => c.main != run);
        if (other > 0) at = other;
      }
    }
    out.add(pool.removeAt(at));
  }
  return out;
}

/// The picks for [input]: Top picks, up to [becauseRows] "Because you watched"
/// rows of up to [take] titles, and the genre chips.
WatchPicks buildPicks(PickInput input, {int take = 20, int becauseRows = 2}) {
  final taste = tasteOf(input.signals, input.nowMs);
  final seen = {for (final s in input.signals) s.title.id};
  final cands = [
    for (final c in pickCandidates(input.rows))
      if (!seen.contains(c.title.id)) c,
  ];
  final nowYear = DateTime.fromMillisecondsSinceEpoch(input.nowMs, isUtc: true).year;
  final words = [for (final s in input.searches) s.trim().toLowerCase()];
  final score = {
    for (final c in cands) c: genreAffinity(c.genres, taste) + _pop(c) + _fresh(c, nowYear) + (_named(c, words) ? _searchWeight : 0),
  };
  int byScore(PickCandidate a, PickCandidate b) {
    final s = score[b]!.compareTo(score[a]!);
    if (s != 0) return s;
    final p = a.place.compareTo(b.place);
    return p != 0 ? p : a.order.compareTo(b.order);
  }

  final top = diversify([...cands]..sort(byScore), take: take);

  // The latest titles whose genres are known, each once.
  final seeds = <PickSignal>[];
  for (final s in [...input.signals]..sort((a, b) => b.at.compareTo(a.at))) {
    if (seeds.length >= becauseRows) break;
    if (s.title.genres.isEmpty || seeds.any((x) => x.title.id == s.title.id)) continue;
    seeds.add(s);
  }
  final because = <BecauseRow>[];
  for (final s in seeds) {
    final like = {for (final g in s.title.genres) genreKey(g): 1.0};
    final fit = {
      for (final c in cands)
        if (genreAffinity(c.genres, like) case final f when f > 0) c: f,
    };
    final items = fit.keys.toList()
      ..sort((a, b) {
        final t = (b.title.type == s.title.type ? 1 : 0).compareTo(a.title.type == s.title.type ? 1 : 0);
        if (t != 0) return t;
        final f = fit[b]!.compareTo(fit[a]!);
        return f != 0 ? f : byScore(a, b);
      });
    if (items.isEmpty) continue;
    because.add(BecauseRow(s.title, [for (final c in items.take(take)) c.title], saved: s.engagement == PickEngagement.saved));
  }

  return WatchPicks(top: [for (final c in top) c.title], personal: taste.isNotEmpty, because: because, genres: genreLinks(input.genres, taste));
}

/// The genre chips from [sources]: each genre once, from the first catalog that
/// offers it, years left out. Genres the person likes come first.
List<GenreLink> genreLinks(List<GenreSource> sources, Map<String, double> taste, {int max = 24}) {
  final by = <String, GenreLink>{};
  for (final s in sources) {
    for (final g in s.options) {
      final k = genreKey(g);
      if (k.isEmpty || RegExp(r'^\d+$').hasMatch(k) || by.containsKey(k)) continue;
      by[k] = GenreLink(genre: g, addonId: s.addonId, type: s.type, catalogId: s.catalogId);
    }
  }
  final order = [...by.keys];
  final keys = [...order]
    ..sort((a, b) {
      final t = (taste[b] ?? 0).compareTo(taste[a] ?? 0);
      return t != 0 ? t : order.indexOf(a).compareTo(order.indexOf(b));
    });
  return [for (final k in keys.take(max)) by[k]!];
}

/// True when working out [input] could hold up the screen.
bool pickWorkIsLarge(PickInput input) => input.signals.length > 200 || input.rows.fold(0, (n, r) => n + r.length) > 400;

/// [buildPicks], on another isolate when the input is large.
Future<WatchPicks> buildPicksSoon(PickInput input) async => pickWorkIsLarge(input) ? Isolate.run(() => buildPicks(input)) : buildPicks(input);

/// The row for "Trending now": a list named trending, else the first row with
/// titles. Null when no row has any.
WatchRow? trendingRow(List<WatchRow> rows) {
  final full = [for (final r in rows) if (r.items.isNotEmpty) r];
  return full.where((r) => '${r.catalog.id} ${r.catalog.name}'.toLowerCase().contains('trending')).firstOrNull ?? full.firstOrNull;
}

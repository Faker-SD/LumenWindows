import 'dart:async';

import '../addons/addon_client.dart';
import '../addons/stremio.dart';
import '../addons/watch_rows.dart' show liveCatalogType;
import '../data/addon_data.dart';
import '../sources/normalize.dart';
import '../store.dart';

/// One addon's live event, found for a game.
typedef AddonEvent = ({int addonId, String addonName, MetaPreview meta});

/// The live events the addons list (a "Live Sports" catalog: "Warriors vs Lakers") that are this game, so
/// its page offers them beside the channels (the owner, 2026-12-04). Every live catalog of every addon that's
/// on is read (kept two minutes), and an event counts when both sides are named in it: their full names,
/// their nicknames or their short names.
/// Every live event the addons list today, to pick one by hand when a game's names don't match its event
/// (the owner, 2026-12-08: Multi said there was nothing, and there was).
Future<List<AddonEvent>> allAddonEvents(Store s) async => _named(s, await _allEvents(s));

/// An event listed without its name (the owner's Sports Streams, 2026-12-08: the list showed only the addon) is
/// asked for its page, which has it, so it can be matched to its game and shown by name. At most 60, none waited
/// on past 6 seconds.
Future<List<AddonEvent>> _named(Store s, List<AddonEvent> l) async {
  final out = List.of(l);
  final blank = [
    for (var k = 0; k < out.length; k++)
      if (out[k].meta.name.trim().isEmpty) k,
  ].take(60).toList();
  await Future.wait([
    for (final k in blank)
      s
          .watchFetch(out[k].addonId, AddonClient.metaPath(out[k].meta.type, out[k].meta.id), parseMeta, fresh: const Duration(minutes: 10))
          .timeout(const Duration(seconds: 6), onTimeout: () => null)
          .then((m) {
            if (m == null || m.name.trim().isEmpty) return;
            final e = out[k].meta;
            out[k] = (
              addonId: out[k].addonId,
              addonName: out[k].addonName,
              meta: MetaPreview(
                id: e.id,
                type: e.type,
                name: m.name,
                poster: e.poster,
                background: e.background,
                logo: e.logo,
                description: (e.description ?? '').isEmpty ? m.description : e.description,
              ),
            );
          }, onError: (_) {}),
  ]);
  return out;
}

Future<List<AddonEvent>> _allEvents(Store s) async {
  final asks = <Future<List<AddonEvent>>>[
    for (final a in s.watchAddons(enabledOnly: true))
      for (final c in a.manifest.catalogs)
        if (liveCatalogType(c.type) && !c.needsExtra)
          s
              .watchFetch(a.id, AddonClient.catalogPath(c.type, c.id), parseMetas, fresh: const Duration(minutes: 2), newest: const Duration(seconds: 8))
              .then((l) => [for (final m in l ?? const <MetaPreview>[]) (addonId: a.id, addonName: a.manifest.name, meta: m)], onError: (_) => <AddonEvent>[]),
  ];
  final seen = <String>{};
  return [
    for (final e in (await Future.wait(asks)).expand((x) => x))
      if (seen.add('${e.addonId}|${e.meta.id}')) e,
  ];
}

/// Each catalog counted the moment it answers, not when the slowest has (the owner, 2026-12-21: the add-ons took
/// too long on a game's page): [onSome] hears the list each time it grows, its events with names first, then
/// those whose names had to be asked for. [only]: one addon's; [kept]: how old a kept list may be, not asked again.
Future<List<AddonEvent>> addonEventsFor(Store s, {required String home, required String away, String homeShort = '', String awayShort = '', void Function(List<AddonEvent> sofar)? onSome, int? only, Duration kept = const Duration(minutes: 2)}) async {
  if (norm(home).isEmpty || norm(away).isEmpty) return const [];
  final seen = <String>{};
  final out = <AddonEvent>[];
  // by the person's own order of addons, whichever answers first (the owner, 2026-12-27: the one played last jumped
  // to the top, and he looks for each where he put it); one addon's own as it lists them
  final addons = s.watchAddons(enabledOnly: true).where((a) => only == null || a.id == only).toList();
  final place = {for (final (i, a) in addons.indexed) a.id: i};
  List<AddonEvent> sorted() => [for (final (i, _) in addons.indexed) ...out.where((e) => place[e.addonId] == i)];
  bool take(AddonEvent e) {
    if (e.meta.name.trim().isEmpty) return false;
    if (!eventIsGame('${e.meta.name} ${e.meta.description ?? ''}', home: home, away: away, homeShort: homeShort, awayShort: awayShort)) return false;
    if (!seen.add('${e.addonId}|${e.meta.id}')) return false;
    out.add(e);
    return true;
  }

  Future<void> one(WatchAddon a, AddonCatalog c) async {
    final List<MetaPreview> l;
    try {
      l = await s.watchFetch(a.id, AddonClient.catalogPath(c.type, c.id), parseMetas, fresh: kept, newest: const Duration(seconds: 8)) ?? const [];
    } catch (_) {
      return;
    }
    final got = [for (final m in l) (addonId: a.id, addonName: a.manifest.name, meta: m)];
    var grew = false;
    for (final e in got) {
      if (take(e)) grew = true;
    }
    if (grew) onSome?.call(sorted());
    final blank = [
      for (final e in got)
        if (e.meta.name.trim().isEmpty) e,
    ];
    if (blank.isEmpty) return;
    grew = false;
    for (final e in await _named(s, blank)) {
      if (take(e)) grew = true;
    }
    if (grew) onSome?.call(sorted());
  }

  await Future.wait([
    for (final a in addons)
      for (final c in a.manifest.catalogs)
        if (liveCatalogType(c.type) && !c.needsExtra) one(a, c),
  ]);
  return sorted();
}

/// The addons that list live events, in the person's order.
List<int> liveAddons(Store s) => [
  for (final a in s.watchAddons(enabledOnly: true))
    if (a.manifest.catalogs.any((c) => liveCatalogType(c.type) && !c.needsExtra)) a.id,
];

DateTime? _warmedAt;

/// Every addon's live events read ahead, names and all, when Sports opens, so a game's page finds them kept
/// (the owner, 2026-12-21). At most once in 90 seconds; nothing waits on it.
void warmAddonEvents(Store s) {
  final now = DateTime.now();
  if (_warmedAt != null && now.difference(_warmedAt!) < const Duration(seconds: 90)) return;
  _warmedAt = now;
  unawaited(allAddonEvents(s).then((_) {}, onError: (_) {}));
}

/// Whether an addon's event names this game, not too strictly (the owner, 2026-12-06: "Athletic Bilbao vs
/// Real Madrid" is the game ESPN calls Athletic Club v Real Madrid). A side is named by its full name,
/// a well-known other name, its short name, or any word of its name that's its own (four letters or more, not
/// one many clubs share, not in the other side's name), where before only its last word counted. The game is
/// the event when both sides are named. A word followed by a club word the team doesn't have ("Manchester City"
/// for Manchester United) doesn't count.
bool eventIsGame(String event, {required String home, required String away, String homeShort = '', String awayShort = ''}) {
  final t = ' ${norm(event)} ';
  final h = norm(home), a = norm(away);
  if (h.isEmpty || a.isEmpty) return false;
  final hw = h.split(' ').toSet(), aw = a.split(' ').toSet();
  final both = hw.intersection(aw);
  bool named(String full, Set<String> words, String short) {
    final mine = full.split(' ');
    final tokens = t.trim().split(' ');
    // "Manchester City" isn't Manchester United, "Los Angeles Clippers" isn't the Lakers: a word of the name's
    // start counts when what follows it is the name's next word, a short tag ("BK", "04") or the end
    bool after(String n, String next) {
      final i = mine.indexOf(n);
      if (_shared.contains(next) && !words.contains(next)) return false;
      return i < 0 || i == mine.length - 1 || next == mine[i + 1] || next.length <= 3 || _between.contains(next);
    }

    bool hit(String n) {
      if (n.contains(' ')) {
        var at = t.indexOf(' $n ');
        while (at >= 0) {
          final rest = t.substring(at + n.length + 2).split(' ');
          if (after(n, rest.isEmpty ? '' : rest.first)) return true;
          at = t.indexOf(' $n ', at + 1);
        }
        return false;
      }
      // one word, or one spelled a little apart: "Rennes" for Rennais, "Brest" for Brestois (the owner, 2026-12-06)
      for (var j = 0; j < tokens.length; j++) {
        if ((tokens[j] == n || _near(n, tokens[j])) && after(n, j + 1 < tokens.length ? tokens[j + 1] : '')) return true;
      }
      return false;
    }

    final strong = {
      full,
      ...?_otherNames[full],
      if (norm(short).length >= 4) norm(short),
      for (final w in words)
        if (w.length >= 4 && !_shared.contains(w) && !_generic.contains(w) && !both.contains(w)) w,
    };
    return strong.any(hit);
  }

  return named(h, hw, homeShort) && named(a, aw, awayShort);
}

/// Two spellings of one name: the same start, four letters or more and most of the shorter word.
bool _near(String a, String b) {
  if (a.length < 4 || b.length < 4) return false;
  var k = 0;
  while (k < a.length && k < b.length && a[k] == b[k]) {
    k++;
  }
  final short = a.length < b.length ? a.length : b.length;
  return k >= 4 && k * 10 >= short * 6;
}

/// Words between the two sides of an event's name.
const _between = {'vs', 'versus', 'contra', 'live', 'today', 'tonight'};

/// Words in many names that say nothing of which club: never a match on their own.
const _generic = {'fc', 'cf', 'sc', 'ac', 'afc', 'cd', 'ud', 'sd', 'ss', 'as', 'us', 'de', 'del', 'la', 'le', 'the', 'and', 'club', 'football', 'calcio', 'team'};

/// Other names the addons use for some clubs.
const _otherNames = {
  'athletic club': ['bilbao', 'athletic bilbao'],
  'paris saint germain': ['psg'],
  'internazionale': ['inter', 'inter milan'],
  'manchester united': ['man utd', 'man united'],
  'manchester city': ['man city'],
  'wolverhampton wanderers': ['wolves'],
  'tottenham hotspur': ['spurs'],
  'bayern munich': ['bayern munchen'],
  'borussia dortmund': ['bvb'],
  'borussia monchengladbach': ['gladbach'],
  'atletico madrid': ['atleti'],
  'sporting cp': ['sporting lisbon'],
  'nottingham forest': ['forest'],
  'sheffield wednesday': ['wednesday'],
};

const _shared = {'united', 'city', 'town', 'county', 'club', 'real', 'athletic', 'sporting', 'rovers', 'wanderers', 'albion', 'state', 'america', 'football', 'stade', 'olympique', 'racing'};

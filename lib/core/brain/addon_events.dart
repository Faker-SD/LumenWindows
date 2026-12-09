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
  final blank = [for (var k = 0; k < out.length; k++) if (out[k].meta.name.trim().isEmpty) k].take(60).toList();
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
              meta: MetaPreview(id: e.id, type: e.type, name: m.name, poster: e.poster, background: e.background, logo: e.logo, description: (e.description ?? '').isEmpty ? m.description : e.description),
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
              .watchFetch(a.id, AddonClient.catalogPath(c.type, c.id), parseMetas, fresh: const Duration(minutes: 2))
              .then((l) => [for (final m in l ?? const <MetaPreview>[]) (addonId: a.id, addonName: a.manifest.name, meta: m)], onError: (_) => <AddonEvent>[]),
  ];
  final seen = <String>{};
  return [
    for (final e in (await Future.wait(asks)).expand((x) => x))
      if (seen.add('${e.addonId}|${e.meta.id}')) e,
  ];
}

Future<List<AddonEvent>> addonEventsFor(Store s, {required String home, required String away, String homeShort = '', String awayShort = ''}) async {
  if (norm(home).isEmpty || norm(away).isEmpty) return const [];
  final asks = <Future<List<AddonEvent>>>[
    for (final a in s.watchAddons(enabledOnly: true))
      for (final c in a.manifest.catalogs)
        if (liveCatalogType(c.type) && !c.needsExtra)
          s
              .watchFetch(a.id, AddonClient.catalogPath(c.type, c.id), parseMetas, fresh: const Duration(minutes: 2))
              .then((l) => [for (final m in l ?? const <MetaPreview>[]) (addonId: a.id, addonName: a.manifest.name, meta: m)], onError: (_) => <AddonEvent>[]),
  ];
  final seen = <String>{};
  final out = <AddonEvent>[];
  for (final e in await _named(s, (await Future.wait(asks)).expand((x) => x).toList())) {
    if (!eventIsGame('${e.meta.name} ${e.meta.description ?? ''}', home: home, away: away, homeShort: homeShort, awayShort: awayShort)) continue;
    if (seen.add('${e.addonId}|${e.meta.id}')) out.add(e);
  }
  return out;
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

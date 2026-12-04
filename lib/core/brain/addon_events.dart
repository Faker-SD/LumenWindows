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
Future<List<AddonEvent>> addonEventsFor(Store s, {required String home, required String away, String homeShort = '', String awayShort = ''}) async {
  final sides = [_names(home, homeShort), _names(away, awayShort)];
  if (sides.any((x) => x.isEmpty)) return const [];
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
  for (final e in (await Future.wait(asks)).expand((x) => x)) {
    final t = ' ${norm('${e.meta.name} ${e.meta.description ?? ''}')} ';
    if (!sides.every((side) => side.any((n) => t.contains(' $n ')))) continue;
    if (seen.add('${e.addonId}|${e.meta.id}')) out.add(e);
  }
  return out;
}

List<String> _names(String full, String short) {
  final f = norm(full);
  if (f.isEmpty) return const [];
  final words = f.split(' ');
  return {
    f,
    // the nickname ("warriors"), not a word many teams share ("united", "city")
    if (words.length > 1 && words.last.length >= 4 && !_shared.contains(words.last)) words.last,
    if (norm(short).length >= 4) norm(short),
  }.toList();
}

const _shared = {'united', 'city', 'town', 'county', 'club', 'real', 'athletic', 'sporting', 'rovers', 'wanderers', 'albion', 'state', 'america', 'football'};

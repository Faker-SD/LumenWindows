import 'stremio.dart';

// Which trailers a title's page shows. A big film can list dozens of teasers,
// spots and clips, so the row keeps the best few: full trailers first, then a
// couple of teasers.

/// At most this many trailers show.
const trailersShown = 6;

/// Of those, at most this many teasers.
const teasersShown = 2;

/// [all] cut to the few worth showing, full trailers kept before teasers, in
/// the order they came.
List<MetaTrailer> trailerPicks(List<MetaTrailer> all) {
  bool teaser(MetaTrailer t) => (t.kind ?? t.name ?? '').toLowerCase().contains('teaser');
  final full = [for (final t in all) if (!teaser(t)) t];
  final teasers = [for (final t in all) if (teaser(t)) t].take(teasersShown);
  final kept = {...full.take(trailersShown - teasers.length), ...teasers};
  return [for (final t in all) if (kept.contains(t)) t];
}

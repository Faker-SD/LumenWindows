import '../addons/streams.dart';

// Which file a download takes when the person didn't pick one: great picture
// at a sensible size, not the biggest file there is (the owner, 2026-11-09).
// ADR 0019.

/// Tier 2: a file this much smaller than the middle one of its quality is
/// taken for a broken or starved encode, and passed over.
const downloadTooSmall = 0.35;

/// Tier 2: 1080p unless even its leanest proper file is bigger than this, for
/// an episode or a film: then 720p. 720p looked soft on Dark (the owner,
/// 2026-11-09), so it is only for files that would take real room.
const download1080MostEpisode = 4 * 1024 * 1024 * 1024;
const download1080MostFilm = 10 * 1024 * 1024 * 1024;

final _remux = RegExp(r'\bremux\b|\bbdremux\b|\biso\b|\bfull\s*bd\b|\bbd(25|50)\b', caseSensitive: false);

bool _isRemux(WatchStream s) => _remux.hasMatch([s.filename ?? '', ...s.lines].join(' '));

/// The smart download: up to 1080p, never a remux while anything else is
/// ready, the smallest file of its quality that still looks like a proper
/// release, and 720p only when that 1080p is over 4 GB for an episode or 10 GB
/// for a film. A 4K file
/// only when it is all there is. In the person's
/// preferred audio language when such a file is ready. Null when nothing ready
/// can download.
WatchStream? smartDownloadStream(List<WatchStream> all, StreamPrefs prefs, {required bool Function(WatchStream) can, bool episode = false}) {
  var pool = [
    for (final s in rankStreams(all, prefs: prefs))
      if (s.instant && can(s) && !(prefs.skipCam && s.cam)) s,
  ];
  if (pool.isEmpty) return null;
  final want = prefs.language;
  if (want != null) {
    final speaks = [for (final s in pool) if (s.languages.contains(want) || (s.languages.isEmpty && want == 'English')) s];
    if (speaks.isNotEmpty) pool = speaks;
  }
  final plain = [for (final s in pool) if (!_isRemux(s)) s];
  if (plain.isNotEmpty) pool = plain;

  WatchStream? best(bool Function(int q) tier) {
    final mine = [for (final s in pool) if (tier(s.quality ?? 0)) s];
    final sized = [for (final s in mine) if ((s.sizeBytes ?? 0) > 0) s];
    if (sized.isEmpty) return mine.firstOrNull;
    final sizes = [for (final s in sized) s.sizeBytes!]..sort();
    final middle = sizes[sizes.length ~/ 2];
    final sane = [for (final s in sized) if (s.sizeBytes! >= middle * downloadTooSmall) s]..sort((a, b) => a.sizeBytes!.compareTo(b.sizeBytes!));
    return sane.firstOrNull;
  }

  final full = best((q) => q >= 1080 && q < 2160);
  final hd = best((q) => q >= 720 && q < 1080);
  final most = episode ? download1080MostEpisode : download1080MostFilm;
  if (full != null && hd != null && (full.sizeBytes ?? 0) > most) return hd;
  return full ?? hd ?? best((q) => q < 720) ?? best((q) => q >= 2160) ?? pool.first;
}

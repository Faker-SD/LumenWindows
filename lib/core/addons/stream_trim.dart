import 'streams.dart';
import 'watch_streams.dart' show StreamGroup;

// Vesper's own stream filters, for every addon at once (the owner's ask,
// 2026-11-10): Movies & Shows' Playback settings, per profile. They cut what
// each addon sent before anything lists or plays it; the addon itself is not
// changed. Off by default.

class StreamTrim {
  const StreamTrim({this.perQuality = 0, this.perLanguage = 0, this.minGb = 0, this.maxGb = 0, this.cachedOnly = false, this.noHevc = false, this.noDv = false});

  /// Most streams of each quality from one addon (4K, 1080p, 720p, the rest); 0 keeps all.
  final int perQuality;

  /// Most streams in each language from one addon; 0 keeps all.
  final int perLanguage;

  /// Smallest and biggest file in GB; 0 is no limit.
  final double minGb;
  final double maxGb;

  /// Only streams ready at once (cached on a debrid service, or direct links).
  final bool cachedOnly;

  /// Leaves out HEVC (x265) and Dolby Vision files, for screens that cannot play them.
  final bool noHevc;
  final bool noDv;

  static const perKey = 'watch.trim.per';
  static const langKey = 'watch.trim.lang';
  static const minKey = 'watch.trim.min';
  static const maxKey = 'watch.trim.max';
  static const cachedKey = 'watch.trim.cached';
  static const hevcKey = 'watch.trim.hevc';
  static const dvKey = 'watch.trim.dv';

  factory StreamTrim.read(String? Function(String name) pref) => StreamTrim(
    perQuality: int.tryParse(pref(perKey) ?? '') ?? 0,
    // Per language was meant for subtitles (owner, 2026-11-10): see subMostPref.
    perLanguage: 0,
    minGb: double.tryParse(pref(minKey) ?? '') ?? 0,
    maxGb: double.tryParse(pref(maxKey) ?? '') ?? 0,
    cachedOnly: pref(cachedKey) == '1',
    noHevc: pref(hevcKey) == '1',
    noDv: pref(dvKey) == '1',
  );

  bool get off => perQuality == 0 && perLanguage == 0 && minGb == 0 && maxGb == 0 && !cachedOnly && !noHevc && !noDv;

  static final _hevc = RegExp(r'\b(hevc|x265|h\.?265)\b', caseSensitive: false);
  static final _dv = RegExp(r'\b(dv|dovi)\b|dolby ?vision', caseSensitive: false);

  bool _keeps(WatchStream s) {
    final words = [s.label, ...s.lines, ?s.filename].join(' ');
    final gb = (s.sizeBytes ?? 0) / (1 << 30);
    if (cachedOnly && !s.instant) return false;
    if (noHevc && _hevc.hasMatch(words)) return false;
    if (noDv && _dv.hasMatch(words)) return false;
    if (s.sizeBytes != null && minGb > 0 && gb < minGb) return false;
    if (s.sizeBytes != null && maxGb > 0 && gb > maxGb) return false;
    return true;
  }

  static int _bucket(WatchStream s) => switch (s.quality ?? 0) { >= 2160 => 2160, >= 1080 => 1080, >= 720 => 720, _ => 0 };

  /// [streams] from one addon, cut, in their own order.
  List<WatchStream> cut(List<WatchStream> streams) {
    if (off) return streams;
    final count = <int, int>{};
    final langs = <String, int>{};
    bool roomQ(WatchStream s) => perQuality == 0 || (count[_bucket(s)] = (count[_bucket(s)] ?? 0) + 1) <= perQuality;
    // A stream that names no language counts as one more of "none".
    bool roomL(WatchStream s) {
      if (perLanguage == 0) return true;
      final l = s.languages.isEmpty ? '' : s.languages.first;
      return (langs[l] = (langs[l] ?? 0) + 1) <= perLanguage;
    }
    return [for (final s in streams) if (_keeps(s) && roomQ(s) && roomL(s)) s];
  }

  List<StreamGroup> cutGroups(List<StreamGroup> groups) => off
      ? groups
      : [for (final g in groups) g.streams.isEmpty ? g : StreamGroup(addonId: g.addonId, addonName: g.addonName, streams: cut(g.streams), problem: g.problem, loading: g.loading, arrived: g.arrived)];
}

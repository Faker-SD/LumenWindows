// The ways to watch a title, as Stremio addons send them, and how Vesper
// picks one. A stream's url is usually signed with the person's debrid key,
// so it is never stored, logged or shown: only what the stream says about itself.

import '../device.dart' show isTv;

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

final _quality = [
  (RegExp(r'2160p|\b4k\b|\buhd\b', caseSensitive: false), 2160),
  (RegExp(r'1440p|\b2k\b', caseSensitive: false), 1440),
  (RegExp(r'1080p|\bfhd\b', caseSensitive: false), 1080),
  (RegExp(r'720p|\bhd\b', caseSensitive: false), 720),
  (RegExp(r'576p|480p|360p|\bsd\b', caseSensitive: false), 480),
];
final _hdr = RegExp(r'\bhdr(10\+?)?\b|\bdv\b|dolby ?vision', caseSensitive: false);
final _size = RegExp(r'(\d+(?:[.,]\d+)?)\s?(TB|GB|MB|GiB|MiB|TiB)\b', caseSensitive: false);
final _group = RegExp('⚙️?\\s*([^\\s|]+)');
// "[RD+]", "[TB⚡]", "cached" or "instant" mean the debrid service already has
// the file. "download" or the hourglass mean it would have to fetch it first.
final _ready = RegExp(r'\[[A-Z]{2,3}\+\]|⚡|\bcached\b|\binstant\b', caseSensitive: false);
final _notReady = RegExp(r'download|⏳|\buncached\b', caseSensitive: false);

/// True when [s]'s addon says the service would still have to fetch it.
bool streamNotReady(WatchStream s) => _notReady.hasMatch(s.label);
// Copies filmed in a cinema, or sent out early to reviewers. TS and TC count
// only in capitals, so a ".ts" file name is not taken for a telesync.
final _cam = RegExp(r'\b(hd-?cam|cam-?rip|cam|hd-?ts|telesync|ts-?rip|telecine|hd-?tc|dvd-?scr|bd-?scr|screener|scr)\b', caseSensitive: false);
final _camCaps = RegExp(r'(?:^|[\s.\-_\[(])(?:TS|TC)(?=[\s.\-_\])]|$)', multiLine: true);

/// The audio languages Settings offers, and how streams spell them.
const watchLanguages = {
  'English': ['english', 'eng', '🇬🇧', '🇺🇸'],
  'Spanish': ['spanish', 'español', 'espanol', 'castellano', 'latino', 'spa', 'esp', '🇪🇸', '🇲🇽'],
  'French': ['french', 'français', 'francais', 'truefrench', 'vff', 'fre', 'fra', '🇫🇷'],
  'German': ['german', 'deutsch', 'ger', 'deu', '🇩🇪'],
  'Italian': ['italian', 'italiano', 'ita', '🇮🇹'],
  'Portuguese': ['portuguese', 'português', 'portugues', 'pt-br', '🇵🇹', '🇧🇷'],
  'Japanese': ['japanese', 'jpn', '🇯🇵'],
  'Hindi': ['hindi', 'hin', '🇮🇳'],
};
final _langs = {
  for (final e in watchLanguages.entries)
    e.key: RegExp('(?<![a-z])(${[for (final w in e.value) RegExp.escape(w)].join('|')})(?![a-z])', caseSensitive: false),
};

/// One way to watch something, from one addon.
class WatchStream {
  WatchStream._({
    required this.addonId,
    required this.addonName,
    required this.url,
    required this.needsTorrent,
    required this.junk,
    required this.label,
    required this.lines,
    required this.quality,
    required this.hdr,
    required this.instant,
    required this.sizeBytes,
    required this.bingeGroup,
    required this.filename,
    required this.releaseGroup,
    required this.headers,
    required this.cam,
    required this.languages,
  });
  final int addonId;
  final String addonName;

  /// The link to play. Holds the person's key: never log, keep or show it.
  final String? url;

  /// Only a torrent, which Vesper has no engine for.
  final bool needsTorrent;

  /// An addon's error or note dressed as a stream, such as AIOStreams' "[❌]".
  final bool junk;

  /// The addon's own first line, such as "[TB⚡] AIOStreams".
  final String label;

  /// What the addon says about the file, line by line.
  final List<String> lines;

  /// 2160, 1080, 720, 480, or null when it doesn't say.
  final int? quality;
  final bool hdr;

  /// The debrid service already has it, so it starts at once.
  final bool instant;
  final int? sizeBytes;
  final String? bingeGroup;
  final String? filename;
  final String? releaseGroup;

  /// Headers the addon asks the player to send.
  final Map<String, String> headers;

  /// A copy filmed in a cinema, or a screener.
  final bool cam;

  /// The audio languages it names, as Settings spells them, such as "English".
  final List<String> languages;

  bool get playable => url != null;

  /// The same stream shown under another addon's name: a game's other event, by the addon that lists it.
  WatchStream under(String name) => WatchStream._(
    addonId: addonId,
    addonName: name,
    url: url,
    needsTorrent: needsTorrent,
    junk: junk,
    label: label,
    lines: lines,
    quality: quality,
    hdr: hdr,
    instant: instant,
    sizeBytes: sizeBytes,
    bingeGroup: bingeGroup,
    filename: filename,
    releaseGroup: releaseGroup,
    headers: headers,
    cam: cam,
    languages: languages,
  );

  @override
  String toString() => '$addonName ${quality ?? '?'}p${instant ? ' instant' : ''}';
}

int? _sizeOf(String text) {
  final m = _size.firstMatch(text);
  if (m == null) return null;
  final n = double.tryParse(m[1]!.replaceAll(',', '.'));
  if (n == null) return null;
  final unit = m[2]!.toUpperCase();
  final mult = unit.startsWith('T') ? 1024 * 1024 * 1024 * 1024 : (unit.startsWith('G') ? 1024 * 1024 * 1024 : 1024 * 1024);
  return (n * mult).round();
}

WatchStream? _stream(Object? s, int addonId, String addonName) {
  if (s is! Map) return null;
  final url = _str(s['url']);
  final hash = _str(s['infoHash']);
  final external = _str(s['externalUrl']) ?? _str(s['ytId']);
  if (url == null && hash == null && external == null) return null;
  final name = _str(s['name']) ?? addonName;
  final desc = _str(s['description']) ?? _str(s['title']) ?? '';
  final hints = s['behaviorHints'] is Map ? s['behaviorHints'] as Map : const {};
  final filename = _str(hints['filename']);
  final all = '$name\n$desc\n${filename ?? ''}';
  final headers = <String, String>{
    if (hints['proxyHeaders'] case {'request': final Map req})
      for (final e in req.entries)
        if (e.key is String && e.value is String) e.key as String: e.value as String,
  };
  final size = hints['videoSize'];
  return WatchStream._(
    addonId: addonId,
    addonName: addonName,
    url: url,
    needsTorrent: url == null && hash != null,
    junk: url == null && hash == null,
    label: name.split('\n').first.trim(),
    lines: [for (final l in desc.split('\n')) if (l.trim().isNotEmpty) l.trim()],
    quality: _quality.where((q) => q.$1.hasMatch(all)).firstOrNull?.$2,
    hdr: _hdr.hasMatch(all),
    instant: url != null && _ready.hasMatch(name) && !_notReady.hasMatch(name),
    sizeBytes: size is num && size > 0 ? size.toInt() : _sizeOf(desc),
    bingeGroup: _str(hints['bingeGroup']),
    filename: filename,
    releaseGroup: _group.firstMatch(desc)?[1],
    headers: headers,
    cam: _cam.hasMatch(all) || _camCaps.hasMatch(all),
    languages: [for (final e in _langs.entries) if (e.value.hasMatch(all)) e.key],
  );
}

/// The streams in one addon's reply. Anything that can't be a stream is dropped.
List<WatchStream> parseStreams(Object? json, {required int addonId, required String addonName}) {
  final list = json is Map ? json['streams'] : null;
  if (list is! List) return const [];
  return [for (final s in list) ?_stream(s, addonId, addonName)];
}

int _tier(WatchStream s) => s.junk ? 4 : (s.needsTorrent ? 3 : (s.instant ? 0 : 1));

/// How a profile likes its streams, from Settings, Playback. The defaults are
/// the settings' own; ranking with no [StreamPrefs] at all keeps the plain order.
class StreamPrefs {
  const StreamPrefs({this.maxQuality = 2160, this.language, this.skipCam = true, this.smaller = false});

  /// "Best quality up to": 2160, 1080 or 720.
  final int maxQuality;

  /// "Prefer audio language", a key of [watchLanguages], or null for any.
  final String? language;

  /// "Skip CAM and screener copies".
  final bool skipCam;

  /// "Prefer smaller files": of the same quality, the smaller first.
  final bool smaller;

  static const maxKey = 'watch.auto.max';
  static const languageKey = 'watch.auto.language';
  static const camKey = 'watch.auto.nocam';
  static const smallerKey = 'watch.auto.smaller';

  /// From the profile's saved settings, read through [pref].
  factory StreamPrefs.read(String? Function(String name) pref) => StreamPrefs(
    // Until chosen, a TV takes up to 1080p: a box that plays 1080p smoothly
    // stutters on 4K (the owner's Google TV, 2026-11-11).
    maxQuality: switch (int.tryParse(pref(maxKey) ?? '')) { final q? when q == 1080 || q == 720 || q == 2160 => q, _ => isTv ? 1080 : 2160 },
    language: watchLanguages.containsKey(pref(languageKey)) ? pref(languageKey) : null,
    skipCam: pref(camKey) != '0',
    smaller: pref(smallerKey) == '1',
  );

  // 0 speaks it, 1 says nothing, 2 names only other languages. Releases that
  // name no language are nearly always English, so for English they count.
  int _speaks(WatchStream s) {
    final want = language;
    if (want == null) return 0;
    if (s.languages.contains(want)) return 0;
    if (s.languages.isEmpty) return want == 'English' ? 0 : 1;
    return 2;
  }
}

/// Best first: ready to play, then what can play, then torrents, then notes.
/// Within each, the sharpest at or under [maxQuality], then the biggest file.
/// With [prefs], their quality cap replaces [maxQuality], copies sink, the
/// language counts before quality, and the file size can favor small.
List<WatchStream> rankStreams(List<WatchStream> all, {int maxQuality = 2160, StreamPrefs? prefs}) {
  final cap = prefs?.maxQuality ?? maxQuality;
  int shut(WatchStream s) => lockedStream(s) ? 1 : 0;
  int over(WatchStream s) => (s.quality ?? 0) > cap ? 1 : 0;
  int cam(WatchStream s) => prefs != null && prefs.skipCam && s.cam ? 1 : 0;
  int lang(WatchStream s) => prefs?._speaks(s) ?? 0;
  final small = prefs?.smaller ?? false;
  return List.of(all)..sort((a, b) {
    for (final d in [shut(a) - shut(b), _tier(a) - _tier(b), cam(a) - cam(b), over(a) - over(b), lang(a) - lang(b), (b.quality ?? 0) - (a.quality ?? 0)]) {
      if (d != 0) return d;
    }
    // A file of unknown size goes after those that say.
    return small ? (a.sizeBytes ?? 1 << 62).compareTo(b.sizeBytes ?? 1 << 62) : (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0);
  });
}

/// One addon's own, for Autoplay "First addon, best quality" (the owner, 2026-12-26: his first addon had a 4K and its
/// 1080p played): what can play, the sharpest under the cap first. Being marked ready only settles a tie; one that
/// says it must be fetched first, a copy or another language still goes after.
List<WatchStream> sharpestFirst(List<WatchStream> own, {StreamPrefs? prefs}) {
  final ranked = rankStreams(own, prefs: prefs);
  final cap = prefs?.maxQuality ?? 2160;
  final at = {for (final (i, s) in ranked.indexed) s: i};
  int late(WatchStream s) => lockedStream(s) || !s.playable ? 3 : (_notReady.hasMatch(s.label) ? 2 : ((prefs?.skipCam ?? false) && s.cam || (s.quality ?? 0) > cap ? 1 : 0));
  return ranked..sort((a, b) {
    for (final d in [late(a) - late(b), (prefs?._speaks(a) ?? 0) - (prefs?._speaks(b) ?? 0), (b.quality ?? 0) - (a.quality ?? 0)]) {
      if (d != 0) return d;
    }
    return at[a]! - at[b]!;
  });
}

/// What autoplay starts: the best ready stream at or under [maxQuality], or
/// under the cap in [prefs], never a copy when they skip those.
WatchStream? bestStream(List<WatchStream> all, {int maxQuality = 2160, StreamPrefs? prefs}) {
  final cap = prefs?.maxQuality ?? maxQuality;
  final noCam = prefs?.skipCam ?? false;
  return rankStreams(all, maxQuality: maxQuality, prefs: prefs).where((s) => s.instant && (s.quality ?? 0) <= cap && !(noCam && s.cam)).firstOrNull;
}

/// The stream list's sort chips.
enum StreamSort { best, quality, size }

/// [all] best first, or sharpest or biggest first with ties kept in best order.
List<WatchStream> sortStreams(List<WatchStream> all, StreamSort by, {StreamPrefs? prefs}) {
  final ranked = rankStreams(all, prefs: prefs);
  if (by == StreamSort.best) return ranked;
  final at = {for (final (i, s) in ranked.indexed) s: i};
  int key(WatchStream s) => by == StreamSort.quality ? (s.quality ?? 0) : (s.sizeBytes ?? -1);
  int shut(WatchStream s) => lockedStream(s) ? 1 : 0;
  return ranked..sort((a, b) => switch (shut(a) - shut(b) != 0 ? shut(a) - shut(b) : key(b).compareTo(key(a))) { 0 => at[a]! - at[b]!, final d => d });
}

/// A stream its addon marks locked (🔒: a premium one not paid for), which goes after the rest (the owner,
/// 2026-12-21).
bool lockedStream(WatchStream s) {
  final t = '${s.label} ${s.lines.join(' ')}';
  return t.contains('\u{1F512}') || t.contains('\u{1F510}');
}

/// The stream list's filter chips. Qualities are either-or; the rest add up.
class StreamFilter {
  const StreamFilter({this.quality = const {}, this.hdr = false, this.instant = false});

  /// 2160 for 4K, 1080 for 1080p (and 1440p).
  final Set<int> quality;
  final bool hdr;
  final bool instant;

  bool get isEmpty => quality.isEmpty && !hdr && !instant;

  bool keep(WatchStream s) {
    final q = s.quality ?? 0;
    if (quality.isNotEmpty && !quality.any((f) => f >= 2160 ? q >= 2160 : q >= f && q < 2160)) return false;
    return (!hdr || s.hdr) && (!instant || s.instant);
  }
}

/// The stream someone chose, remembered without its link, so the same release
/// can be found again in a fresh list next time.
class StreamPick {
  const StreamPick({required this.addonId, this.bingeGroup, this.filename, this.firstLine, this.addonName, this.release});
  factory StreamPick.of(WatchStream s) => StreamPick(
    addonId: s.addonId,
    bingeGroup: s.bingeGroup,
    filename: s.filename,
    firstLine: s.lines.firstOrNull,
    addonName: s.addonName,
    release: dashRelease(s.lines.firstOrNull) ?? dashRelease(s.filename),
  );
  final int addonId;
  final String? bingeGroup;
  final String? filename;
  final String? firstLine;

  /// The addon by name, as the phone and the TV name it (another device's pick has no id here).
  final String? addonName;

  /// The release's group ("qxr", the word after the last dash), for a show with no packs.
  final String? release;

  WatchStream? find(List<WatchStream> all) {
    final mine = all.where((s) => (s.addonId == addonId || (addonName != null && s.addonName == addonName)) && s.playable);
    WatchStream? at(bool Function(WatchStream) same) => mine.where(same).firstOrNull;
    return (bingeGroup == null ? null : at((s) => s.bingeGroup == bingeGroup)) ??
        (filename == null ? null : at((s) => s.filename == filename)) ??
        (firstLine == null ? null : at((s) => s.lines.firstOrNull == firstLine)) ??
        // the next episode's file from the same group (the owner, 2026-12-24: it took another source)
        (release == null ? null : at((s) => (dashRelease(s.lines.firstOrNull) ?? dashRelease(s.filename)) == release));
  }

  Map<String, Object?> toJson() => {'addon': addonId, 'binge': ?bingeGroup, 'file': ?filename, 'line': ?firstLine, 'name': ?addonName, 'rel': ?release};

  static StreamPick fromJson(Map<String, Object?> j) => StreamPick(
    addonId: j['addon'] as int,
    bingeGroup: j['binge'] as String?,
    filename: j['file'] as String?,
    firstLine: j['line'] as String?,
    addonName: j['name'] as String?,
    release: j['rel'] as String?,
  );
}

/// A release's group: the word after the last dash of [line] ("...H265-QxR" is "qxr"), or its last [bracketed]
/// word, as the phone and the TV read it; null when there is none.
String? dashRelease(String? line) {
  final first = line?.split('\n').first.trim() ?? '';
  final b = RegExp(r'\[([^\]]+)\]\s*$').firstMatch(first);
  if (b != null) return b[1]!.toLowerCase();
  return RegExp(r'-([A-Za-z0-9]+)(\.[a-z0-9]{2,4})?\s*$').firstMatch(first)?[1]?.toLowerCase();
}

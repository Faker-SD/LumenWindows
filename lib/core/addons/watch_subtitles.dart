import 'dart:async';

import '../data/addon_data.dart';
import '../data/player_prefs.dart';
import '../store.dart';
import 'streams.dart';

// Subtitles from addons such as OpenSubtitles, and which audio and subtitle
// track the Movies & Shows player turns on by itself. Subtitle links are kept
// in memory only, for the stream playing, and never logged or shown.

/// One subtitle file an addon offers.
class AddonSubtitle {
  const AddonSubtitle({required this.id, required this.url, required this.lang, required this.addonId, required this.addonName, this.label});
  final String id;

  /// Where the file is. Never log, keep or show it.
  final String url;

  /// The addon's language code, such as "eng" or "fre".
  final String lang;
  final int addonId;
  final String addonName;

  /// The addon's own name for the file, often the release it was made for.
  final String? label;

  /// How the player knows this one among the stream's own tracks.
  String get key => '$addonKeyHead$addonId:$id';
}

const addonKeyHead = 'addon:';

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// The subtitles in one addon's reply. Anything without a link is dropped.
List<AddonSubtitle> parseSubtitles(Object? json, {required int addonId, required String addonName}) {
  final list = json is Map ? json['subtitles'] : null;
  if (list is! List) return const [];
  return [
    for (final (i, s) in list.indexed)
      if (s is Map && _str(s['url']) != null && (_str(s['url'])!.startsWith('http://') || _str(s['url'])!.startsWith('https://')))
        AddonSubtitle(
          id: _str(s['id']) ?? '$i',
          url: _str(s['url'])!,
          lang: (_str(s['lang']) ?? 'und').toLowerCase(),
          addonId: addonId,
          addonName: addonName,
          label: _str(s['label']) ?? _str(s['name']) ?? _str(s['title']),
        ),
  ];
}

/// The addon path for [id]'s subtitles, with what the stream says about its file.
String subtitlesPath(String type, String id, {String? filename, int? size, String? hash}) {
  final extra = [
    if (hash != null) 'videoHash=${Uri.encodeComponent(hash)}',
    if (size != null && size > 0) 'videoSize=$size',
    if (filename != null) 'filename=${Uri.encodeComponent(filename)}',
  ].join('&');
  final head = 'subtitles/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}';
  return extra.isEmpty ? '$head.json' : '$head/$extra.json';
}

// Codes subtitle addons use that the language list does not.
const _moreCodes = {'pob': 'pt', 'pb': 'pt', 'ptbr': 'pt', 'pt-br': 'pt', 'spl': 'es', 'ea': 'es', 'ze': 'zh'};

/// The language a track or subtitle code stands for, when Vesper knows it.
ContentLanguage? languageOf(String? code) {
  if (code == null) return null;
  final c = code.toLowerCase().trim();
  return contentLanguage(_moreCodes[c]) ?? contentLanguages.where((l) => l.code == c || l.tags.contains(c)).firstOrNull;
}

/// "English", or the code itself in capitals when Vesper has no name for it.
String languageName(String code) => languageOf(code)?.name ?? (code == 'und' ? 'Other' : code.toUpperCase());

bool _isLang(String? code, ContentLanguage want) => code != null && (languageOf(code)?.code == want.code);

/// Where the Subtitles panel puts tracks that say no language.
const unknownLanguage = 'Unknown language';

/// The panel's name for a track's or subtitle's language: [unknownLanguage]
/// when it says none, else as [languageName].
String subtitleLanguageName(String? code) {
  final c = code?.trim().toLowerCase();
  return c == null || c.isEmpty || c == 'und' ? unknownLanguage : languageName(c);
}

/// The code of a language a track's title names in full, such as "English
/// SDH", for a track that reports no language of its own.
String? languageInTitle(String? title) {
  if (title == null) return null;
  final words = title.toLowerCase().split(_split).toSet();
  return contentLanguages.where((l) => words.contains(l.name.toLowerCase())).firstOrNull?.code;
}

/// The release name to match subtitles against: the file name, or the first line.
String? releaseName(WatchStream s) => s.filename ?? s.lines.firstOrNull;

final _split = RegExp(r'[^a-z0-9]+');
Set<String> _words(String s) => {for (final w in s.toLowerCase().split(_split)) if (w.length > 1) w};
Set<String> _subWords(AddonSubtitle s) => _words([?s.label, s.id, Uri.decodeComponent(Uri.tryParse(s.url)?.pathSegments.lastOrNull ?? '')].join(' '));

/// How many words of [release] the subtitle's name shares. More is a closer match.
int releaseScore(AddonSubtitle s, String? release) {
  if (release == null) return 0;
  return _words(release).intersection(_subWords(s)).length;
}

// The end of a file name, which says nothing about the release.
const _fileEnds = {'mkv', 'mp4', 'avi', 'm4v', 'mov', 'webm', 'ts', 'srt', 'ass', 'vtt', 'sub'};

/// True when the subtitle was made for this very file: its name holds the
/// release's last word, most often the group that made it, and at least
/// three of the release's words in all. Sharing only the title and episode is
/// not enough.
bool matchesRelease(AddonSubtitle s, String? release) {
  if (release == null) return false;
  final words = [for (final w in release.toLowerCase().split(_split)) if (w.length > 1 && !_fileEnds.contains(w)) w];
  if (words.length < 3) return false;
  final mine = _subWords(s);
  return mine.contains(words.last) && words.toSet().intersection(mine).length >= 3;
}

/// What a stream's own subtitle track holds, in plain words, when its title
/// says so: "Full", "For the hard of hearing" or "Only foreign speech".
String? subtitleKind(String? title) {
  if (title == null) return null;
  final t = title.toLowerCase();
  final w = t.split(_split).toSet();
  if (w.contains('forced') || w.contains('foreign')) return 'Only foreign speech';
  if (w.contains('sdh') || w.contains('cc') || w.contains('hi') || w.contains('hoh') || w.contains('deaf') || t.contains('hearing')) return 'For the hard of hearing';
  if (w.contains('signs')) return 'Only signs and songs';
  if (w.contains('full') || w.contains('complete') || w.contains('dialogue')) return 'Full';
  return null;
}

/// A subtitle codec in words: text or pictures, and the format's short name.
String subtitleCodecName(String codec) => switch (codec.toLowerCase()) {
  'subrip' || 'srt' => 'Text, SRT',
  'ass' || 'ssa' => 'Styled text, ASS',
  'webvtt' => 'Text, WebVTT',
  'mov_text' => 'Text',
  'hdmv_pgs_subtitle' || 'pgssub' => 'Pictures, PGS',
  'dvd_subtitle' || 'dvdsub' => 'Pictures, DVD',
  'dvb_subtitle' => 'Pictures, DVB',
  final c => c.toUpperCase(),
};

/// Closest to the release first. Ties keep the addons' own order.
List<AddonSubtitle> rankSubtitles(List<AddonSubtitle> all, {String? release}) {
  final scored = [for (final (i, s) in all.indexed) (s, releaseScore(s, release), i)];
  scored.sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$3 - b.$3);
  return [for (final s in scored) s.$1];
}

/// One language's subtitles, closest to the release first.
class SubtitleGroup {
  const SubtitleGroup(this.name, this.subtitles, {this.matches = const {}});
  final String name;
  final List<AddonSubtitle> subtitles;

  /// The keys of those made for this very file, as [matchesRelease].
  final Set<String> matches;
}

/// By language: [wanted] first, then the rest by name.
List<SubtitleGroup> groupSubtitles(List<AddonSubtitle> all, {String? release, ContentLanguage? wanted}) {
  final by = <String, List<AddonSubtitle>>{};
  for (final s in rankSubtitles(all, release: release)) {
    by.putIfAbsent(languageName(s.lang), () => []).add(s);
  }
  final names = by.keys.toList()
    ..sort((a, b) {
      if (wanted != null && (a == wanted.name) != (b == wanted.name)) return a == wanted.name ? -1 : 1;
      return a.compareTo(b);
    });
  return [
    for (final n in names) SubtitleGroup(n, by[n]!, matches: {for (final s in by[n]!) if (matchesRelease(s, release)) s.key}),
  ];
}

/// A show's remembered audio language, or its subtitles: a code, or [subtitlesOff].
String showAudioPref(String showId) => 'watch.audio.$showId';
String showSubtitlesPref(String showId) => 'watch.subs.$showId';
const subtitlesOff = 'off';

/// The audio track to turn on, from (id, language) pairs: the show's own
/// choice first, then the Playback page's. Null leaves the stream's default.
String? chooseAudio(List<(String, String?)> tracks, {String? show, String? global}) {
  final want = show != null ? languageOf(show) : wantedLanguage(global);
  if (want == null) return null;
  return tracks.where((t) => _isLang(t.$2, want)).firstOrNull?.$1;
}

/// What the player does about subtitles once a stream has started.
sealed class SubtitleChoice {
  const SubtitleChoice();
}

/// Addon subtitles are still on their way, and may have the one wanted.
class SubtitleWait extends SubtitleChoice {
  const SubtitleWait();
}

/// Leave them as the stream has them.
class SubtitleLeave extends SubtitleChoice {
  const SubtitleLeave();
}

class SubtitleOff extends SubtitleChoice {
  const SubtitleOff();
}

/// One of the stream's own tracks, by id.
class SubtitleTrackPick extends SubtitleChoice {
  const SubtitleTrackPick(this.id);
  final String id;
}

class SubtitleAddonPick extends SubtitleChoice {
  const SubtitleAddonPick(this.subtitle);
  final AddonSubtitle subtitle;
}

/// The show's choice comes first. Otherwise, with subtitles set to come on, the
/// stream's own track in the preferred language, then an addon's, then, as the
/// main player does, the stream's first track. [addon] is already ranked.
SubtitleChoice chooseSubtitle({
  required List<(String, String?)> embedded,
  required List<AddonSubtitle> addon,
  required bool addonDone,
  String? show,
  String? global,
  bool auto = false,
}) {
  if (show == subtitlesOff) return const SubtitleOff();
  if (show == null && !auto) return const SubtitleLeave();
  final want = show != null ? languageOf(show) : wantedLanguage(global);
  if (want != null) {
    final own = embedded.where((t) => _isLang(t.$2, want)).firstOrNull;
    if (own != null) return SubtitleTrackPick(own.$1);
    final theirs = addon.where((s) => _isLang(s.lang, want)).firstOrNull;
    if (theirs != null) return SubtitleAddonPick(theirs);
    if (!addonDone) return const SubtitleWait();
  }
  if (show == null && embedded.isNotEmpty) return SubtitleTrackPick(embedded.first.$1);
  return const SubtitleLeave();
}

extension WatchSubtitles on Store {
  /// Asks every enabled addon with subtitles for [id] at once, for stream [s].
  /// [onList] hears everything found so far each time one answers, and [done]
  /// once all have. Nothing is kept: the links stay with this one stream.
  Future<void> loadSubtitles(String type, String id, WatchStream s, void Function(List<AddonSubtitle> found, bool done) onList) async {
    final askers = [
      for (final a in watchAddons(enabledOnly: true))
        if (a.manifest.serves('subtitles', type, id)) a,
    ];
    if (askers.isEmpty) return onList(const [], true);
    final path = subtitlesPath(type, id, filename: s.filename, size: s.sizeBytes);
    final found = <AddonSubtitle>[];
    var left = askers.length;
    await Future.wait([
      for (final a in askers)
        () async {
          try {
            final c = await addonClient(a.id);
            if (c != null) found.addAll(parseSubtitles(await c.fetch(path), addonId: a.id, addonName: a.manifest.name));
          } catch (_) {
            // One addon that fails leaves the others' subtitles.
          }
          left--;
          if (!closed) onList(List.of(found), left == 0);
        }(),
    ]);
  }
}

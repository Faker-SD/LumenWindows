import 'streams.dart';
import 'watch_next.dart';
import 'watch_subtitles.dart' show languageOf;

// What the Movies & Shows player says about what is playing, when it offers to
// skip a part, and when it asks whether anyone is still watching. Plain sums,
// so they test without video.

final _dv = RegExp(r'\bdv\b|dolby ?vision|\bdovi\b', caseSensitive: false);
final _hdrPlus = RegExp(r'hdr10\+|hdr10plus', caseSensitive: false);
final _atmos = RegExp(r'atmos', caseSensitive: false);
// "5.1" or "DDP5.1", but not "S01E05.1080p" nor a size such as "2.0 GB".
final _channels = RegExp(r'(?<!\d)([257])[ .]([01])(?!\d|\s?[KMGT]i?B)', caseSensitive: false);

// Read in this order, so "DD+" is not read as "DD", nor "DTS-HD" as "DTS".
final _formats = [
  (RegExp(r'truehd', caseSensitive: false), 'TrueHD'),
  (RegExp(r'dts[- .]?hd|dts[- .]?ma|dts[-:]?x', caseSensitive: false), 'DTS-HD'),
  (RegExp(r'\bdts\b', caseSensitive: false), 'DTS'),
  (RegExp(r'dd\+|\bddp|e-?ac-?3', caseSensitive: false), 'DD+'),
  (RegExp(r'\bdd\b|\bdd(?=[257][ .][01])|\bac-?3\b', caseSensitive: false), 'DD'),
  (RegExp(r'\baac', caseSensitive: false), 'AAC'),
  (RegExp(r'\bopus\b', caseSensitive: false), 'Opus'),
  (RegExp(r'\bflac\b', caseSensitive: false), 'FLAC'),
];

// The engine's codec names, for a stream whose description says nothing.
const _codecs = {'eac3': 'DD+', 'ac3': 'DD', 'truehd': 'TrueHD', 'dts': 'DTS', 'aac': 'AAC', 'opus': 'Opus', 'flac': 'FLAC', 'mp3': 'MP3'};

String? _layout(int? count) => switch (count) {
  1 => '1.0',
  2 => '2.0',
  6 => '5.1',
  8 => '7.1',
  _ => null,
};

/// "4K · HDR · DD+ 5.1 · English": the picture and sound of what is playing,
/// from the stream's own description and, when the engine knows, its tracks.
/// [audioCodec] and [audioChannels] are the engine's, [audioLang] the track's code.
String playingLine(WatchStream s, {String? audioCodec, int? audioChannels, String? audioLang}) {
  final text = [s.label, ...s.lines, ?s.filename].join('\n');
  final hdr = !s.hdr ? null : (_dv.hasMatch(text) ? 'Dolby Vision' : (_hdrPlus.hasMatch(text) ? 'HDR10+' : 'HDR'));
  final format = _formats.where((f) => f.$1.hasMatch(text)).firstOrNull?.$2 ?? _codecs[audioCodec?.toLowerCase()];
  final m = _channels.firstMatch(text);
  final layout = _layout(audioChannels) ?? (m == null ? null : '${m[1]}.${m[2]}');
  final sound = [?format, ?layout, if (_atmos.hasMatch(text)) 'Atmos'].join(' ');
  return [
    if (s.quality != null) qualityName(s.quality!),
    ?hdr,
    if (sound.isNotEmpty) sound,
    ?languageOf(audioLang)?.name,
  ].join(' · ');
}

/// The quiet line under the title: what is playing, then where it comes from.
String watchStreamLine(WatchStream s, {String? audioCodec, int? audioChannels, String? audioLang}) {
  final playing = playingLine(s, audioCodec: audioCodec, audioChannels: audioChannels, audioLang: audioLang);
  return [if (playing.isNotEmpty) playing, s.addonName].join(' · ');
}

enum SkipKind { intro, recap, credits }

/// A part of the file that can be skipped: from [start] to [to].
class SkipSpot {
  const SkipSpot(this.kind, this.start, this.to);
  final SkipKind kind;
  final Duration start;
  final Duration to;

  String get label => switch (kind) {
    SkipKind.intro => 'Skip intro',
    SkipKind.recap => 'Skip recap',
    SkipKind.credits => 'Skip credits',
  };

  @override
  bool operator ==(Object other) => other is SkipSpot && other.kind == kind && other.start == start && other.to == to;
  @override
  int get hashCode => Object.hash(kind, start, to);
}

final _intro = RegExp(r'\b(intro|opening)\b', caseSensitive: false);
final _recap = RegExp(r'\b(recap|previously)\b', caseSensitive: false);
final _outro = RegExp(r'\b(credits?|ending|outro)\b', caseSensitive: false);

/// The Skip card shows this long after a part starts. It comes back with the controls.
const skipShowFor = Duration(seconds: 10);

/// What can be skipped at [position], from the file's chapter names. A chapter
/// titled just "The End" is the story's last scene, never credits. Credits in
/// the first half are opening credits, so they skip as the intro.
SkipSpot? skipAt(List<WatchChapter> chapters, Duration position, Duration length) {
  for (final (i, c) in chapters.indexed) {
    final to = i + 1 < chapters.length ? chapters[i + 1].start : length;
    if (position < c.start || position >= to) continue;
    final name = c.title.trim();
    if (name.toLowerCase() == 'the end') return null;
    final kind = _intro.hasMatch(name)
        ? SkipKind.intro
        : (_recap.hasMatch(name) ? SkipKind.recap : (_outro.hasMatch(name) ? SkipKind.credits : null));
    if (kind == null || to - position < const Duration(seconds: 2)) return null;
    final early = length > Duration.zero && c.start.inMilliseconds < length.inMilliseconds / 2;
    return SkipSpot(kind == SkipKind.credits && early ? SkipKind.intro : kind, c.start, to);
  }
  return null;
}

/// Episodes in a row with no key or mouse press before Vesper asks "Still watching?".
const stillWatchingAfter = 3;

/// The year to show from an addon's release info, such as "2026-" or "2019–2022".
String? yearOf(String? releaseInfo) => releaseInfo == null ? null : RegExp(r'\d{4}').firstMatch(releaseInfo)?[0];

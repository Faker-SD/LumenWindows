import 'dart:convert';

import 'package:crypto/crypto.dart';

final _superscripts = RegExp('[ʰ-ˤᴬ-ᵪᶛ-ᶿ⁰-ₜⱼ-ⱽ²³¹]+');
final _prefix = RegExp(r'^\s*([A-Z0-9]{2,4}|\d?[A-Za-z]{1,5}\+?)\s*[:|]\s*');
final _bracket = RegExp(r'[\[(][^\])]*[\])]');
final _qualityTag = RegExp(
  r'\b(8k|4k|uhd|fhd|hd|sd|hevc|h265|h264|raw|\d{3,4}p|\d{2,3}fps)\b',
  caseSensitive: false,
);
final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

const _folds = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'é': 'e', 'è': 'e', 'ê': 'e',
  'ë': 'e', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o',
  'õ': 'o', 'ø': 'o', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n', 'ß': 'ss',
};

/// Lower-cased, accent-free, single-spaced. The form every match compares on.
/// True when every word of [asked] is somewhere in [fields], so `lakers warriors`
/// finds a game with one team in each column.
bool hasWords(String asked, Iterable<String?> fields) {
  final hay = norm(fields.whereType<String>().join(' '));
  return norm(asked).split(' ').every(hay.contains);
}

String norm(String? input) {
  if (input == null) return '';
  final lower = input.toLowerCase().replaceAll(_superscripts, ' ');
  final folded = lower.split('').map((c) => _folds[c] ?? c).join();
  return folded.replaceAll(_nonWord, ' ').trim();
}

final _edgeMarks = RegExp(r'[\s/|]+$');
final _gaps = RegExp(r'\s+');

/// A provider's channel or group name without its raised letters.
String plainLabel(String name) => cleanSuperscripts(name).replaceFirst(_edgeMarks, '').replaceAll(_gaps, ' ').trim();

/// What the search index is asked for. Every word may be the start of a longer
/// one, and `fox 5` also finds `FOX5`.
String searchTerms(String text) {
  final words = norm(text).split(' ').where((t) => t.isNotEmpty).toList();
  if (words.isEmpty) return '';
  String quoted(List<String> w) => w.map((t) => '"$t"*').join(' ');
  final joined = [
    for (var i = 1; i < words.length; i++)
      if (int.tryParse(words[i]) != null) quoted([...words.take(i - 1), '${words[i - 1]}${words[i]}', ...words.skip(i + 1)]),
  ];
  return joined.isEmpty ? quoted(words) : '(${quoted(words)})${joined.map((j) => ' OR ($j)').join()}';
}

/// Removes runs of small raised letters, the way providers write `ᵁᴴᴰ`. One
/// raised 2 or 3 alone is part of a name, as in `Alien³`, and becomes a number.
String cleanSuperscripts(String input) => input.replaceAllMapped(_superscripts, (m) => switch (m[0]) {
  '²' => ' 2',
  '³' => ' 3',
  _ => ' ',
});

/// `4K: V SPORT ᵁᴴᴰ ³⁸⁴⁰ᵖ` becomes `V SPORT`.
String cleanName(String raw) {
  var s = raw.replaceAll(_superscripts, ' ');
  s = s.replaceFirst(_prefix, '');
  s = s.replaceAll(_bracket, ' ').replaceAll(_qualityTag, ' ');
  s = s.replaceAll(RegExp(r'[|•]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.isEmpty ? raw.trim() : s;
}

/// uhd | fhd | hd | sd, or null when the name says nothing.
String? qualityOf(String raw) {
  final s = raw.toLowerCase().replaceAll(_superscripts, ' ');
  final sup = raw.contains('ᵁᴴᴰ') || raw.contains('³⁸⁴⁰');
  if (sup || RegExp(r'\b(8k|4k|uhd|2160p?|3840p?)\b').hasMatch(s)) return 'uhd';
  if (RegExp(r'\b(fhd|1080[pi]?)\b').hasMatch(s) || raw.contains('ᶠᴴᴰ')) return 'fhd';
  if (RegExp(r'\b(hd|720p?)\b').hasMatch(s) || raw.contains('ᴴᴰ')) return 'hd';
  if (RegExp(r'\bsd\b').hasMatch(s)) return 'sd';
  return null;
}

int qualityRank(String? q) => switch (q) {
  'uhd' => 4,
  'fhd' => 3,
  'hd' => 2,
  _ => 1,
};

/// Rows like `######## SPORTS ########` that providers use as section headers.
bool isDivider(String? name) {
  if (name == null) return false;
  final t = name.trim();
  if (t.isEmpty) return true;
  if (RegExp(r'^[#=\-*~_+. ]{3,}').hasMatch(t) || RegExp(r'[#=\-*~_+]{3,}$').hasMatch(t)) {
    return true;
  }
  return norm(t).isEmpty;
}

/// Events, 24/7 loops and radio have no guide entry to find.
bool needsNoGuide(String name, {bool radio = false}) {
  if (radio) return true;
  return _noGuideWords.hasMatch(name);
}

final _noGuideWords = RegExp(r'\b(event|live event|ppv|24\s*/\s*7|247)\b', caseSensitive: false);

String variantKeyFor({String? tvgIdNorm, required String clean}) {
  if (tvgIdNorm != null && tvgIdNorm.isNotEmpty) return 'id:$tvgIdNorm';
  return 'n:${norm(clean)}';
}

String shortHash(String input) => sha1.convert(utf8.encode(input)).toString().substring(0, 16);

/// Stable across refreshes so favorites and history outlive a re-sync.
String channelKeyFor({required int playlistId, String? streamId, String? tvgId, required String name}) {
  if (streamId != null && streamId.isNotEmpty) return 'p$playlistId:s$streamId';
  return 'p$playlistId:${shortHash('${tvgId ?? ''}|$name')}';
}

/// Token overlap, 0 to 100.
int nameSimilarity(String a, String b) {
  final ta = a.split(' ').where((t) => t.isNotEmpty).toSet();
  final tb = b.split(' ').where((t) => t.isNotEmpty).toSet();
  if (ta.isEmpty || tb.isEmpty) return 0;
  final inter = ta.intersection(tb).length;
  return (100 * inter / ta.union(tb).length).round();
}

int levenshtein(String a, String b, {int max = 3}) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    var best = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final v = [cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      cur[j] = v;
      if (v < best) best = v;
    }
    if (best > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

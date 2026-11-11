import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:http/http.dart' as http;

import '../sources/stremio.dart';
import '../store.dart';

/// One badge: shown on a stream whose name or details match [pattern].
class BadgeRule {
  const BadgeRule(this.pattern, this.label, {this.color, this.image, this.text, this.border});
  final RegExp pattern;
  final String label;

  /// Its fill; none is an outline, as most of Nuvio's.
  final Color? color;

  /// A picture shown in place of the label, as Nuvio's badge sets have.
  final String? image;

  /// The label's own colour and the outline's, when the set gives them.
  final Color? text;
  final Color? border;
}

// Nuvio's patterns start with inline flags such as (?i), which Dart's
// RegExp does not read; every badge matches without regard to case anyway.
RegExp _re(String p) => RegExp(p.replaceFirst(RegExp(r'^\(\?[imsux]+\)'), ''), caseSensitive: false);

/// The badges Vesper knows by itself: quality, source, HDR, codec and sound.
final builtInBadges = <BadgeRule>[
  BadgeRule(_re(r'\b(2160p|4k|uhd)\b'), '4K'),
  BadgeRule(_re(r'\b1080p\b'), '1080p'),
  BadgeRule(_re(r'\b720p\b'), '720p'),
  BadgeRule(_re(r'\bremux\b'), 'Remux'),
  BadgeRule(_re(r'\b(blu-?ray|bdrip|brrip)\b'), 'BluRay'),
  BadgeRule(_re(r'\bweb-?(dl|rip)?\b'), 'WebDL'),
  BadgeRule(_re(r'\b(dolby ?vision|dovi|dv)\b'), 'Vision'),
  BadgeRule(_re(r'\bhdr10\+'), 'HDR10+'),
  BadgeRule(_re(r'\bhdr(10)?\b'), 'HDR'),
  BadgeRule(_re(r'\b(hevc|x265|h\.?265)\b'), 'HEVC'),
  BadgeRule(_re(r'\b(avc|x264|h\.?264)\b'), 'AVC'),
  BadgeRule(_re(r'\bav1\b'), 'AV1'),
  BadgeRule(_re(r'\batmos\b'), 'Atmos'),
  BadgeRule(_re(r'\b(truehd|true-hd)\b'), 'TrueHD'),
  BadgeRule(_re(r'\bdts(-?hd|-?x)?\b'), 'DTS'),
  BadgeRule(_re(r'\b7\.1\b'), '7.1'),
  BadgeRule(_re(r'\b5\.1\b'), '5.1'),
  BadgeRule(_re(r'(\bcached\b|⚡|\[\+\]|\bRD\+)'), 'Cached', color: const Color(0xFFD4A84A)),
];

final _size = RegExp(r'(\d+(?:[.,]\d+)?)\s*(GB|GiB|MB|MiB|TB)\b', caseSensitive: false);

/// A stream's badges, in the order of the rules, each once, then its size.
List<BadgeRule> badgesFor(AddonStream s, List<BadgeRule> rules) {
  final text = '${s.name}\n${s.title}';
  final seen = <String>{};
  final out = <BadgeRule>[
    for (final r in rules)
      if (r.pattern.hasMatch(text) && seen.add(r.label)) r,
  ];
  // HDR10+ says HDR already.
  if (seen.contains('HDR10+')) out.removeWhere((r) => r.label == 'HDR');
  final size = _size.allMatches(text).lastOrNull;
  if (size != null) out.add(BadgeRule(_size, 'SIZE ${size[1]!.replaceAll(',', '.')} ${size[2]!.toUpperCase().replaceAll('I', '')}'));
  return out;
}

Color? _hex(Object? v) {
  if (v is! String) return null;
  final h = v.replaceFirst('#', '');
  final n = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  final c = n == null || (h.length != 6 && h.length != 8) ? null : Color(n);
  return c == null || c.a == 0 ? null : c;
}

/// Reads badge rules written as JSON: a list of {"pattern", "label", "color"},
/// or {"builtIn": false, "badges": [...]} to drop Vesper's own. "match" or
/// "regex" also name the pattern, and "name" or "text" the label.
///
/// Nuvio's badge sets ({"filters": [...], "groups": [...]}, as Badger makes
/// them) are read too, with their pictures and colours, in place of Vesper's.
({List<BadgeRule> rules, bool builtIn}) readBadgeRules(String json) {
  final j = jsonDecode(json);
  final nuvio = j is Map && j['filters'] is List;
  final list = j is List ? j : (j is Map ? (j['badges'] ?? j['filters']) : null);
  if (list is! List) throw const FormatException('No list of badges in it.');
  final rules = <BadgeRule>[];
  for (final x in list) {
    if (x is! Map || x['isEnabled'] == false) continue;
    final p = x['pattern'] ?? x['match'] ?? x['regex'];
    final l = x['label'] ?? x['name'] ?? x['text'];
    if (p is! String || l is! String || l.trim().isEmpty) continue;
    final RegExp re;
    try {
      re = _re(p);
    } on FormatException {
      continue; // a pattern Dart cannot read is left out, not the whole set
    }
    final image = x['imageURL'] ?? x['imageUrl'] ?? x['image'];
    rules.add(BadgeRule(re, l.trim(), color: _hex(x['color'] ?? x['tagColor']), image: image is String && image.startsWith('http') ? image : null, text: _hex(x['textColor']), border: _hex(x['borderColor'])));
  }
  if (rules.isEmpty) throw const FormatException('No badge in it has a pattern and a label.');
  return (rules: rules, builtIn: !nuvio && !(j is Map && j['builtIn'] == false));
}

const _badgesPref = 'addons.badges';
const _badgesOnPref = 'addons.badges_on';

String? _cachedJson;
List<BadgeRule> _cached = builtInBadges;

extension StreamBadgePrefs on Store {
  bool get badgesOn => pref(_badgesOnPref) != '0';
  set badgesOn(bool v) => setPref(_badgesOnPref, v ? '1' : '0');

  /// The badge rules saved from a file, a web address or pasted, as JSON; empty is none.
  String get badgeJson => pref(_badgesPref) ?? '';

  /// Vesper's own rules, with the owner's first.
  List<BadgeRule> get badgeRules {
    final j = badgeJson;
    if (j == _cachedJson) return _cached;
    _cachedJson = j;
    try {
      final got = j.isEmpty ? null : readBadgeRules(j);
      _cached = got == null ? builtInBadges : [...got.rules, if (got.builtIn) ...builtInBadges];
    } on Object {
      _cached = builtInBadges;
    }
    return _cached;
  }

  /// Takes badge rules from a file's path, a web address or JSON itself.
  /// Only the rules are kept, never the address. Gives the number read.
  Future<int> loadBadges(String from) async {
    final t = from.trim();
    final String json;
    if (t.startsWith('https://') || t.startsWith('http://')) {
      final res = await http.get(Uri.parse(t)).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw FormatException('That address answered ${res.statusCode}.');
      json = utf8.decode(res.bodyBytes);
    } else if (!t.startsWith('[') && !t.startsWith('{')) {
      final f = File(t.replaceAll('"', ''));
      if (!await f.exists()) throw const FormatException('No file at that path.');
      json = await f.readAsString();
    } else {
      json = t;
    }
    final n = readBadgeRules(json).rules.length;
    setPref(_badgesPref, json);
    return n;
  }

  void clearBadges() => setPref(_badgesPref, '');
}

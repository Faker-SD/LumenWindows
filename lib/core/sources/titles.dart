import 'normalize.dart';

/// What one provider line says about a movie or series.
class TitleFacts {
  const TitleFacts({required this.label, required this.key, this.year, this.quality, this.hdr = false, this.lang});

  /// The name to show, without prefixes, tags or year.
  final String label;

  /// `base|year`, with nothing after the bar when no year is known. Copies of a
  /// title share this. See [settleTitles] for copies with no year.
  final String key;
  final int? year;

  /// uhd | fhd | hd | sd, or null when nothing says.
  final String? quality;
  final bool hdr;

  /// A two-letter code from [languageNames], `multi`, or null when nothing says.
  final String? lang;
}

const languageNames = {
  'en': 'English', 'fr': 'French', 'de': 'German', 'es': 'Spanish', 'it': 'Italian', 'pt': 'Portuguese', 'nl': 'Dutch', 'pl': 'Polish',
  'ru': 'Russian', 'tr': 'Turkish', 'ar': 'Arabic', 'hi': 'Hindi', 'ko': 'Korean', 'ja': 'Japanese', 'zh': 'Chinese', 'sv': 'Swedish',
  'no': 'Norwegian', 'da': 'Danish', 'fi': 'Finnish', 'el': 'Greek', 'ro': 'Romanian', 'hu': 'Hungarian', 'cs': 'Czech', 'uk': 'Ukrainian',
  'he': 'Hebrew', 'fa': 'Persian', 'ur': 'Urdu', 'ta': 'Tamil', 'te': 'Telugu', 'ml': 'Malayalam', 'multi': 'Several languages',
};

// Provider marks, in capitals as they appear. Codes first, then spelled out.
const _languageTags = {
  'EN': 'en', 'ENG': 'en', 'ENGLISH': 'en', 'FR': 'fr', 'FRA': 'fr', 'FRE': 'fr', 'FRENCH': 'fr', 'TRUEFRENCH': 'fr', 'VF': 'fr', 'VFF': 'fr', 'VOSTFR': 'fr',
  'DE': 'de', 'GER': 'de', 'DEU': 'de', 'GERMAN': 'de', 'ES': 'es', 'ESP': 'es', 'SPA': 'es', 'SPANISH': 'es', 'LAT': 'es', 'LATINO': 'es', 'CASTELLANO': 'es',
  'IT': 'it', 'ITA': 'it', 'ITALIAN': 'it', 'PT': 'pt', 'POR': 'pt', 'BR': 'pt', 'PT-BR': 'pt', 'PORTUGUESE': 'pt', 'NL': 'nl', 'NLD': 'nl', 'DUTCH': 'nl',
  'PL': 'pl', 'POL': 'pl', 'POLISH': 'pl', 'RU': 'ru', 'RUS': 'ru', 'RUSSIAN': 'ru', 'TR': 'tr', 'TUR': 'tr', 'TURKISH': 'tr',
  'AR': 'ar', 'ARA': 'ar', 'ARB': 'ar', 'ARABIC': 'ar', 'HI': 'hi', 'HIN': 'hi', 'HINDI': 'hi', 'KO': 'ko', 'KOR': 'ko', 'KOREAN': 'ko',
  'JA': 'ja', 'JP': 'ja', 'JPN': 'ja', 'JAPANESE': 'ja', 'ZH': 'zh', 'CN': 'zh', 'CHI': 'zh', 'CHINESE': 'zh', 'MANDARIN': 'zh', 'CANTONESE': 'zh',
  'SE': 'sv', 'SV': 'sv', 'SWE': 'sv', 'SWEDISH': 'sv', 'NO': 'no', 'NOR': 'no', 'NORWEGIAN': 'no', 'DK': 'da', 'DAN': 'da', 'DANISH': 'da',
  'FI': 'fi', 'FIN': 'fi', 'FINNISH': 'fi', 'GR': 'el', 'GRE': 'el', 'GREEK': 'el', 'RO': 'ro', 'ROM': 'ro', 'ROMANIAN': 'ro', 'HU': 'hu', 'HUN': 'hu', 'HUNGARIAN': 'hu',
  'CZ': 'cs', 'CZE': 'cs', 'CZECH': 'cs', 'UA': 'uk', 'UKR': 'uk', 'UKRAINIAN': 'uk', 'HE': 'he', 'HEB': 'he', 'HEBREW': 'he', 'FA': 'fa', 'PER': 'fa', 'FARSI': 'fa', 'PERSIAN': 'fa',
  'UR': 'ur', 'URDU': 'ur', 'TA': 'ta', 'TAM': 'ta', 'TAMIL': 'ta', 'TE': 'te', 'TEL': 'te', 'TELUGU': 'te', 'ML': 'ml', 'MAL': 'ml', 'MALAYALAM': 'ml',
  'MULTI': 'multi', 'MULTISUB': 'multi', 'MULTISUBS': 'multi', 'MULTI-SUB': 'multi', 'MULTI-SUBS': 'multi', 'MULTI-AUDIO': 'multi', 'DUAL': 'multi', 'DUAL-AUDIO': 'multi',
  'UK': 'en', 'US': 'en', 'USA': 'en', 'GB': 'en', 'AU': 'en', 'CA': 'en', 'NZ': 'en',
};

// Countries are kept on a series: `US - The Office` and `UK - The Office` are two
// different shows, and `(US)` in brackets already stays in the name.
const _countries = {'UK', 'US', 'USA', 'GB', 'AU', 'CA', 'NZ'};

// Marks that are also words people put at the start of a title. `IT: Chapter Two`
// and `NO: Time to Die` are not provider marks, so these need `|` or ` - ` to count.
const _wordLike = {'IT', 'US', 'NO', 'HE', 'TE', 'TOP', 'NEW', 'MAX', 'SKY', 'HOT', 'PRIME', 'APPLE', 'STAN'};

const _sourceTags = {
  'NF', 'NETFLIX', 'AMZ', 'AMAZON', 'PRIME', 'DSNP', 'DSN', 'DISNEY', 'DISNEY+', 'D+', 'HBO', 'HMAX', 'MAX', 'ATV', 'ATV+', 'APPLE', 'APPLE+', 'HULU', 'PMT', 'PARAMOUNT', 'PARAMOUNT+',
  'PCOK', 'PEACOCK', 'STAN', 'CRAVE', 'SKY', 'CANAL', 'CANAL+', 'MGM', 'SHOWTIME', 'STARZ', 'SHAHID', 'OSN', 'VIU', 'MUBI', 'VOD', 'VIP', 'TOP', 'NEW', 'HOT', 'POD', 'SHAM',
  'SUB', 'SUBS', 'SUBBED', 'DUB', 'DUBS', 'DUBBED',
};

const _qualityTags = {'8K', '4K', 'UHD', 'FHD', 'HD', 'SD', 'HDR', 'HDR10', 'HDR10+', 'HEVC', 'H265', 'H264', 'X265', 'X264', '3D', 'BLURAY', 'BLU-RAY', 'REMUX', '2160P', '1080P', '720P', '480P', '3840P'};

// Bracketed only, because `Extended` is an ordinary word on its own.
final _editionWords = RegExp(r"^(extended|uncut|unrated|remastered|theatrical|director'?s|cut|edition|version|imax|final|special|anniversary|\d{1,3}th)$", caseSensitive: false);

// Always a tag, wherever it sits at the end of a name.
final _strongTail = RegExp(r"^(?:8k|4k|uhd|fhd|2160p|1080[pi]|720p|480p|3840p|hdr(?:10)?\+?|hevc|[xh]\.?26[45](?:-\w+)?|10-?bit|web-?dl|web-?rip|blu-?ray|br-?rip|bd-?rip|dvd-?rip|hd-?rip|hdtv|remux|ac3|aac|dts|atmos|5\.1|7\.1|multi-?subs?|multi-?audio|dual-?audio|vostfr|truefrench)$", caseSensitive: false);

// Only in capitals, and only when the name around it is not in capitals too:
// `Cam` and `The Good German` are films.
const _weakTail = {'HD', 'SD', 'CAM', 'TS', 'HDCAM', 'HDTS', 'DV', 'MULTI', 'DUAL', 'SUB', 'SUBS', 'DUB', 'DUBBED', 'SUBBED'};

final _twoWordTail = RegExp(r'\s+(?:dolby\s+(?:vision|atmos|audio)|multi\s+subs?|dual\s+audio)\s*$', caseSensitive: false);
final _brackets = RegExp(r'[\[({]([^\])}]*)[\])}]');
final _yearOnly = RegExp(r'^\s*((?:19|20)\d{2})(?:\s*[-–]\s*(?:(?:19|20)\d{2})?)?\s*$');
final _year = RegExp(r'^(?:19|20)\d{2}$');
final _pipePrefix = RegExp(r'^\s*\|?\s*([^\s|:]{1,14}(?:\s[^\s|:]{1,8})?)\s*\|\s*');
final _boxPrefix = RegExp(r'^\s*\[\s*([^\]]{1,14})\s*\]\s*[-:|]?\s*');
final _roundPrefix = RegExp(r'^\s*\(\s*([^)]{1,14})\s*\)\s*[-:|]?\s*');
final _dashPrefix = RegExp(r'^\s*([^\s:|]{1,14})\s*(?:\s[-–—]\s|[-–—]\s)\s*');
final _colonPrefix = RegExp(r'^\s*([^\s:|]{1,14})\s*:\s+');
final _subsTag = RegExp(r'^[A-Z]{2,3}-(?:SUBS?|DUBS?|S|D)$');
final _dual = RegExp(r'^[A-Z0-9]{2,3}[-/][A-Z0-9]{2,3}$');

// A provider's shelf code, such as `4K-SC` or `AR-IN-S`. It starts with a country
// or a resolution, which keeps `WALL-E` and `X-MEN` out.
final _shelfCode = RegExp(r'^(?:[A-Z]{2}|4K|8K)(?:-[A-Z0-9+]{1,5})+$');
const _shelfWords = {'SOC', 'IR', 'MV', 'PK', 'SC', 'XXX'};
final _edgeMarks = RegExp(r'^[\s\-–—:|/,.]+|[\s\-–—:|/,]+$');
final _spaces = RegExp(r'\s+');
final _dotted = RegExp('[._]');
final _dots = RegExp('[._]+');
final _releaseWord = RegExp(r'(?:^|\s)(?:8k|4k|uhd|fhd|2160p|1080p|720p)(?:\s|$)', caseSensitive: false);
final _setOff = RegExp(r'[-–—|/:]$');
final _endMarks = RegExp(r'[\s\-–—|/:]+$');
final _joiners = RegExp('[-/]');
final _bracketWords = RegExp(r'[\s,/+&]+');
final _letterOrNumber = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _letter = RegExp(r'\p{L}', unicode: true);
final _lower = RegExp(r'\p{Ll}', unicode: true);
final _word = RegExp(r'\p{L}{3}', unicode: true);
final _apostrophes = RegExp("['’`´]");
final _trailingArticle = RegExp(r'^(.+),\s*(the|a|an)$', caseSensitive: false);
final _hdr = RegExp(r'\b(?:hdr(?:10)?\+?|dolby\s*vision|dovi|hlg)(?![a-z0-9])', caseSensitive: false);
final _hdrCaps = RegExp(r'(?<![A-Za-z0-9])DV(?![A-Za-z0-9])|ᴴᴰᴿ');
final _languageWord = RegExp(r'(?<![\p{L}\p{N}])(?:english|french|german|spanish|latino|italian|portuguese|dutch|polish|russian|turkish|arabic|hindi|korean|japanese|chinese|swedish|norwegian|danish|finnish|greek|romanian|hungarian|czech|ukrainian|hebrew|persian|urdu|tamil|telugu|malayalam|multi[\s-]*subs?|multi[\s-]*audio)(?![\p{L}\p{N}])', caseSensitive: false, unicode: true);

/// A mark's meaning, for a token in capitals.
bool _isTag(String t) => _languageTags.containsKey(t) || _sourceTags.contains(t) || _qualityTags.contains(t) || _subsTag.hasMatch(t);

/// `4K-DE` and `EN/FR`: two marks written as one.
bool _isDouble(String t) => _dual.hasMatch(t) && t.split(_joiners).every(_isTag);

/// Anything in a `|` or `[ ]` mark can only be a mark, as long as a real title is
/// left after it and it is written in capitals or known by name.
bool _anyMark(String t) => !_lower.hasMatch(t) || _isTag(t.toUpperCase());

bool _bracketTag(String inner) {
  final words = inner.trim().split(_bracketWords).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return true;
  return words.every((w) {
    final up = w.toUpperCase();
    if (_countries.contains(up)) return false;
    if (_editionWords.hasMatch(w)) return true;
    if (w.length < 4 && w != up) return false;
    return _isTag(up) || _isDouble(up) || _strongTail.hasMatch(w);
  });
}

bool _titleLeft(String rest) => _letter.hasMatch(rest.replaceAll(_brackets, ' '));

class _Marks {
  String? lang;
  String? country;

  void note(String mark) {
    final up = mark.trim().toUpperCase();
    for (final t in [up, ...up.split(_joiners)]) {
      final code = _languageTags[t];
      if (code == null) continue;
      if (_countries.contains(t)) country ??= t;
      if (lang == null || (lang == 'en' && _countries.contains(t) == false)) lang = code;
    }
  }
}

/// Takes provider marks off the front of a name, one at a time.
String _dropPrefixes(String input, _Marks marks) {
  var s = input;
  for (var i = 0; i < 4; i++) {
    final rest = _prefixOnce(s, marks);
    if (rest == null || !_titleLeft(rest)) break;
    s = rest;
  }
  return s;
}

String? _prefixOnce(String s, _Marks marks) {
  for (final (pattern, any) in [(_boxPrefix, true), (_roundPrefix, false)]) {
    final m = pattern.firstMatch(s);
    if (m == null) continue;
    final inner = m[1]!.trim();
    if (_yearOnly.hasMatch(inner)) continue;
    if (any ? _anyMark(inner) : (_isTag(inner.toUpperCase()) && !_countries.contains(inner.toUpperCase()))) {
      marks.note(inner);
      return s.substring(m.end);
    }
  }
  final pipe = _pipePrefix.firstMatch(s);
  if (pipe != null && _anyMark(pipe[1]!.replaceAll(' ', ''))) {
    marks.note(pipe[1]!);
    return s.substring(pipe.end);
  }
  final dash = _dashPrefix.firstMatch(s);
  if (dash != null && (_isTag(dash[1]!) || _isDouble(dash[1]!) || _shelfCode.hasMatch(dash[1]!) || _shelfWords.contains(dash[1]))) {
    marks.note(dash[1]!);
    return s.substring(dash.end);
  }
  final colon = _colonPrefix.firstMatch(s);
  if (colon != null && !_wordLike.contains(colon[1]) && !_countries.contains(colon[1]) && (_isTag(colon[1]!) || _isDouble(colon[1]!))) {
    marks.note(colon[1]!);
    return s.substring(colon.end);
  }
  final space = s.trimLeft().split(' ').first;
  if (s.trimLeft().length > space.length && _qualityTags.contains(space) && _titleLeft(s.trimLeft().substring(space.length))) {
    return s.trimLeft().substring(space.length);
  }
  return null;
}

/// Takes brackets that hold only a year or tags out of a name. Others stay:
/// `(500) Days of Summer`, `The Office (US)`.
(String, int?) _dropBrackets(String input, _Marks marks) {
  int? year;
  final s = input.replaceAllMapped(_brackets, (m) {
    final inner = m[1]!;
    final y = _yearOnly.firstMatch(inner);
    if (y != null) {
      year ??= int.parse(y[1]!);
      return ' ';
    }
    if (_bracketTag(inner)) {
      marks.note(inner);
      for (final w in inner.split(_spaces)) {
        marks.note(w);
      }
      return ' ';
    }
    return m[0]!;
  });
  return (s, year);
}

/// Takes tags off the end, then a bare year if something shows the name is a
/// release name. `Blade Runner 2049` and `Space 1999` end in numbers too, so a
/// year on its own at the end is left where it is.
(String, int?) _dropTail(String input, int? known, bool dotted, _Marks marks) {
  var s = input.trim();
  var year = known;
  var tagged = dotted;
  for (var pass = 0; pass < 12; pass++) {
    final before = s;
    s = s.replaceFirst(_edgeMarks, '');
    final two = _twoWordTail.firstMatch(s);
    if (two != null && _letter.hasMatch(s.substring(0, two.start))) {
      if (two[0]!.toLowerCase().contains('multi') || two[0]!.toLowerCase().contains('dual')) marks.lang ??= 'multi';
      tagged = true;
      s = s.substring(0, two.start);
      continue;
    }
    final at = s.lastIndexOf(' ');
    if (at < 1) break;
    final head = s.substring(0, at).trimRight();
    final last = s.substring(at + 1);
    final up = last.toUpperCase();
    final afterMark = _setOff.hasMatch(head);
    final capsAround = !_lower.hasMatch(head);
    final bareHead = head.replaceFirst(_endMarks, '');
    if (!_letterOrNumber.hasMatch(bareHead)) break;
    if (_strongTail.hasMatch(last)) {
      marks.note(last);
      tagged = true;
      s = bareHead;
    } else if ((last == up && (!capsAround || afterMark)) && (_weakTail.contains(up) || (_languageTags.containsKey(up) && !_countries.contains(up))) || (afterMark && _isTag(up) && !_countries.contains(up))) {
      marks.note(last);
      tagged = true;
      s = bareHead;
    } else if (_year.hasMatch(last) && (tagged || afterMark || year != null)) {
      if (year == null || year == int.parse(last)) {
        year ??= int.parse(last);
        s = bareHead;
      } else {
        break;
      }
    } else if (s == before) {
      break;
    }
  }
  return (s, year);
}

/// The form two copies of a title are compared on.
String titleBase(String label) => norm(label.replaceAll(_apostrophes, '').replaceAll('&', ' and '));

/// Reads a provider's line for a movie or series. [group] is the provider's
/// category, which often says the quality when the name does not. [year] is one
/// the provider sends, used when the name has none.
TitleFacts readTitle(String raw, {String kind = 'movie', String? group, int? year}) {
  final marks = _Marks();
  var s = cleanSuperscripts(raw).trim();
  final dotted = !s.contains(' ') && s.contains(_dotted) && _word.hasMatch(s);
  if (dotted) s = s.replaceAll(_dots, ' ').trim();
  s = _dropPrefixes(s, marks);
  final (body, bracketYear) = _dropBrackets(s, marks);
  final tagged = _releaseWord.hasMatch(body);
  final (tail, found) = _dropTail(body.replaceAll(_spaces, ' '), bracketYear ?? year, dotted || tagged, marks);
  var label = tail.replaceFirst(_edgeMarks, '').replaceAll(_spaces, ' ').trim();
  if (!_letterOrNumber.hasMatch(label)) label = raw.trim();
  final turned = _trailingArticle.firstMatch(label);
  if (turned != null) label = '${turned[2]} ${turned[1]}';
  if (kind == 'series' && marks.country != null && !label.contains('(')) label = '$label (${marks.country == 'USA' ? 'US' : marks.country})';
  var base = titleBase(label);
  // Nothing readable, such as a name of symbols: it stays alone rather than
  // joining every other name like it.
  if (base.isEmpty) base = '#${shortHash(raw)}';
  final tags = raw.replaceFirst(tail, ' ');
  final said = group == null ? null : (_groups[group] ??= _readGroup(group));
  return TitleFacts(
    label: label,
    key: '$base|${found ?? ''}',
    year: found,
    quality: qualityOf(tags) ?? said?.quality,
    hdr: _hdr.hasMatch(tags) || _hdrCaps.hasMatch(tags) || (said?.hdr ?? false),
    lang: marks.lang ?? said?.lang,
  );
}

// A handful of groups cover a whole catalog, so each is read once.
final _groups = <String, ({String? quality, bool hdr, String? lang})>{};

({String? quality, bool hdr, String? lang}) _readGroup(String group) => (quality: qualityOf(group), hdr: _hdr.hasMatch(group) || _hdrCaps.hasMatch(group), lang: _langOf(group));

String? _langOf(String group) {
  final marks = _Marks();
  _dropPrefixes(cleanSuperscripts(group), marks);
  if (marks.lang != null) return marks.lang;
  final word = _languageWord.firstMatch(group)?[0];
  if (word == null) return null;
  marks.note(word.replaceAll(_spaces, '-'));
  return marks.lang;
}

/// The language a channel or group name marks, as a code from [languageNames]:
/// a mark at the start (`ES:`, `DE |`), a word such as Spanish, or a code on its
/// own (`Disney+ SE 02`). Past the first word, marks that are also words are
/// skipped, and a name all in capitals is read by its first word only.
String? markedLanguage(String name) {
  final said = _langOf(name);
  if (said != null && said != 'multi') return said;
  final words = name.split(_nonWord).where((w) => w.isNotEmpty).toList();
  final caps = name == name.toUpperCase();
  for (final (i, w) in words.indexed) {
    if (i > 0 && caps) break;
    if (i > 0 && _wordLike.contains(w)) continue;
    final code = w.length >= 2 && w == w.toUpperCase() ? _languageTags[w] : null;
    if (code != null && code != 'multi') return code;
  }
  return said;
}

final _nonWord = RegExp(r'[^\p{L}\p{N}+]+', unicode: true);

/// What a title's year is, read back from its key.
int? keyYear(String key) => int.tryParse(key.substring(key.lastIndexOf('|') + 1));

String keyBase(String key) => key.substring(0, key.lastIndexOf('|'));

/// The year at the end of a base, for a name such as `Devorador 2026`. See
/// [settleTitles].
(String, int)? trailingYear(String base) {
  final at = base.lastIndexOf(' ');
  if (at < 1) return null;
  final y = base.substring(at + 1);
  return _year.hasMatch(y) ? (base.substring(0, at), int.parse(y)) : null;
}

/// Ranks a version for choosing. An unlabelled one may be anything, so it sits
/// above a copy that says it is SD.
int versionRank(String? quality) => switch (quality) {
  'uhd' => 4,
  'fhd' => 3,
  'hd' => 2,
  null => 1,
  _ => 0,
};

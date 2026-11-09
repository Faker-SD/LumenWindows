// How sure a channel and a guide name are the same station. A provider's guide
// often carries the same name in several countries ("La 1" in Spain and in
// Switzerland), and names differ by a number ("Sky Sport 2" and "Sky Sport 5"),
// so shared words alone are not enough. The channel's country comes from a tag
// on its group or its name, however the provider writes it, and the guide's
// from the first word of its name, `es ...`.
//
// Built against one large account and meant for any. Codes are only ever
// compared with each other, so AR meaning Arabic on one account and Argentina
// on another changes nothing. An account that never tags a country keeps the
// name-only matching it always had. See docs/ARCHITECTURE.md, Guide matching.

/// Strong enough to link without asking: the same name, in a country both the
/// channel and the guide say.
const guideSure = 90;

/// A guide id carrying more names than this is a placeholder some provider
/// uses for many unrelated channels, one real account had 433 on one id, and
/// a name match against it means nothing.
const crowdedGuide = 40;

/// The guide ids worth matching names against, as an SQL condition on `g`.
const usableGuide = 'g.guide_id IN (SELECT guide_id FROM guide_name GROUP BY guide_id HAVING count(*) <= $crowdedGuide)';

// Two-letter tags that mean a country, as providers write them, with the ones
// that stand for another code folded in.
const _countries = {
  'us': 'us', 'usa': 'us', 'uk': 'uk', 'gb': 'uk', 'ca': 'ca', 'au': 'au', 'nz': 'nz', 'ie': 'ie',
  'de': 'de', 'at': 'at', 'ch': 'ch', 'fr': 'fr', 'be': 'be', 'nl': 'nl', 'lu': 'lu',
  'es': 'es', 'pt': 'pt', 'it': 'it', 'gr': 'gr', 'cy': 'cy', 'tr': 'tr', 'pl': 'pl', 'ro': 'ro',
  'bg': 'bg', 'hr': 'hr', 'rs': 'rs', 'sr': 'rs', 'ba': 'ba', 'bh': 'ba', 'al': 'al', 'mk': 'mk',
  'si': 'si', 'me': 'me', 'cg': 'me', 'cz': 'cz', 'sk': 'sk', 'hu': 'hu', 'ru': 'ru', 'ua': 'ua',
  'lt': 'lt', 'lv': 'lv', 'ee': 'ee', 'se': 'se', 'no': 'no', 'dk': 'dk', 'fi': 'fi', 'is': 'is',
  'br': 'br', 'arg': 'arg', 'mx': 'mx', 'cl': 'cl', 'co': 'co', 'pe': 'pe', 've': 've', 'uy': 'uy',
  // Arabic on some accounts, Argentina on others. Only equality is ever checked.
  'ar': 'ar', 'il': 'il', 'ir': 'ir', 'in': 'in', 'hindi': 'in', 'pk': 'pk', 'ph': 'ph', 'th': 'th',
  'id': 'id', 'my': 'my', 'jp': 'jp', 'kr': 'kr', 'afr': 'afr', 'za': 'za', 'ng': 'ng',
  'cr': 'cr', 'pa': 'pa', 'do': 'do', 'pr': 'pr', 'gt': 'gt', 'hn': 'hn', 'sv': 'sv', 'ec': 'ec', 'bo': 'bo', 'py': 'py',
  'eg': 'eg', 'sa': 'sa', 'ae': 'ae', 'qa': 'qa', 'kw': 'kw', 'ma': 'ma', 'dz': 'dz', 'tn': 'tn', 'lb': 'lb',
};

// Tags that name a region rather than a country.
const _regions = {'asia', 'afr', 'africa', 'la', 'latam', 'latin', 'eu', 'euro', 'mena', 'arab', 'arabic', 'exyu', 'yu', 'nordic', 'carib', 'caribbean', 'intl', 'int', 'world', 'balkan'};

// A place tag at the start of a group or a name, as providers write them:
// "US| ", "US | ", "US: ", "[US] ", "(UK) ", "USA - ", "UK ▎ ".
// A closing bracket ends the tag by itself.
final _leadTag = RegExp(r'^[^\p{L}\p{N}]*([A-Za-z]{2,7})(?:[\]\)]|\s*(?:[:|▎»•/]|-\s|\s-))', unicode: true);

// Leading words that name a package or a picture, not the station.
const _packages = {'vip', '4k', '8k', 'hd', 'tv', 'go', 'now', 'wow', 'ii', 'en', 'm', 'vo', 'skygo', 'gold'};

// Packages that only exist in one country: Movistar and Vodafone in Spain, NOW
// in the UK, WOW in Germany, YES in Israel.
const _packageCountry = {'m': 'es', 'vo': 'es', 'now': 'uk', 'skygo': 'uk', 'wow': 'de', 'ii': 'il'};

// Words that describe the picture or the copy rather than the station.
const _fill = {'hd', 'fhd', 'uhd', 'sd', '4k', '8k', 'hevc', 'h265', 'h264', 'raw', 'low', 'bit', 'hq', 'lq', 'sat', 'fps', '60fps', 'backup', 'hdr'};

/// What a group says about where its channels are from.
const regionOnly = '?';

/// A channel's country from its group, such as `ES| MOVISTAR`. [regionOnly]
/// when the group is tagged with a region or a package, such as `LA|` or
/// `ASIA|`: the provider sorts by place, but this place could be several
/// countries. Null when the group has no tag, as with a provider that never
/// says, where names alone have to do.
String? groupCountry(String? group) {
  final tag = _tagOf(group);
  if (tag == null) return null;
  return _countries[tag] ?? (_regions.contains(tag) ? regionOnly : null);
}

/// A country a channel's own name starts with, such as `UK: Sky Sports 1`.
/// Only a country: a word like ESPN before a colon is part of the name.
String? nameCountry(String? name) => _countries[_tagOf(name) ?? ''];

/// The channel's country, from its group first and then its name.
String? channelCountry(String? group, String? name) => groupCountry(group) ?? nameCountry(name);

String? _tagOf(String? text) {
  if (text == null) return null;
  final hit = _leadTag.firstMatch(text.trim());
  return hit?[1]?.toLowerCase();
}

/// A name with its country and package tags taken off the front, and its
/// picture words dropped, as a set of words and the country it named.
GuideName guideWords(String name) {
  final all = name.split(' ').where((w) => w.isNotEmpty).toList();
  String? country;
  var at = 0;
  // Two tags at most: `ca en discovery`, `ii yes sport`.
  while (at < all.length - 1 && at < 2) {
    final w = all[at];
    final c = _countries[w];
    if (c != null) {
      country ??= c;
    } else if (_packages.contains(w)) {
      country ??= _packageCountry[w];
    } else {
      break;
    }
    at++;
  }
  final words = {for (final w in all.skip(at)) if (!_fill.contains(w)) w};
  return (words: words, country: country, digits: {for (final w in words) if (_number.hasMatch(w)) w});
}

final _number = RegExp(r'^\d+$');

typedef GuideName = ({Set<String> words, String? country, Set<String> digits});

/// 0 to 100 for a normalized channel name against a normalized guide name.
/// [country] is the channel's, from its group. [plus] marks a channel whose
/// name had a `+`, which a normalized name has lost and which often means a
/// different station, as with V Sport and V Sport+.
int guideScore(String feed, String guide, {String? country, bool plus = false}) => scoreNames(guideWords(feed), guideWords(guide), country: country, plus: plus);

/// [guideScore] for names already split, which the index keeps.
int scoreNames(GuideName a, GuideName b, {String? country, bool plus = false}) {
  if (a.words.isEmpty || b.words.isEmpty) return 0;
  final mine = a.country ?? country;
  final shared = a.words.where(b.words.contains).length;
  var score = (100 * shared / (a.words.length + b.words.length - shared)).round();
  final same = shared == a.words.length && shared == b.words.length;
  final agreed = mine != null && mine == b.country;
  // A provider that never tags a country leaves names as the only evidence.
  final untagged = mine == null;
  // Every word of a longer name inside the guide's is good evidence, not proof.
  // Where the provider does tag places, only when the countries agree.
  if (!same && a.words.length > 1 && shared == a.words.length) score = agreed || untagged ? (score < 75 ? 75 : score) : (score > 70 ? 70 : score);
  // Sure when the countries agree, or when nothing says any country. A name
  // with only one side saying where it is from, or a region that could be
  // several countries, is often a different station somewhere else.
  if (same) score = agreed || (untagged && b.country == null) ? 100 : (untagged ? 92 : 85);
  // A different country, or a different number, is a different station.
  if (mine != null && b.country != null && mine != b.country && score > 45) score = 45;
  // Only when the channel has a number: a local station's guide name often adds
  // one, as "Fox Fresno" is "fox 26 kmph fresno".
  if (a.digits.isNotEmpty && (a.digits.length != b.digits.length || !a.digits.containsAll(b.digits)) && score > 40) score = 40;
  if (plus && score >= guideSure) score = guideSure - 5;
  return score;
}

/// True when two guide names are the same station under different ids, such as
/// an HD and a 4K copy, so a tie between them is no doubt at all.
bool sameStation(String x, String y) {
  final a = guideWords(x);
  final b = guideWords(y);
  return a.country == b.country && a.words.length == b.words.length && a.words.containsAll(b.words);
}
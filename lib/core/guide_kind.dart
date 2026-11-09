/// Says whether this guide has carried categories, set by the importer because
/// finding out from the table would mean reading all of it.
const guideKindsPref = 'guide.kinds';

/// The kinds the Guide can tint, in legend order, with what they are called.
const programmeKinds = <String, String>{'sports': 'Sports', 'news': 'News', 'movies': 'Movies', 'kids': 'Kids', 'docs': 'Documentary', 'shows': 'Entertainment', 'music': 'Music'};

// Checked in this order, so a children's film counts as kids. Guides write these
// in many languages, and DVB ones send phrases such as `Movie / Drama`.
const _words = <String, List<String>>{
  'kids': ['children', 'kids', 'animation', 'cartoon', 'anime', 'kinder', 'infantil', 'enfants', 'jeunesse', 'bambini'],
  'sports': ['sport', 'football', 'soccer', 'basketball', 'baseball', 'hockey', 'tennis', 'golf', 'racing', 'deporte', 'fussball', 'fußball'],
  'news': ['news', 'current affairs', 'weather', 'nachrichten', 'noticias', 'journal', 'actualit', 'telegiornale'],
  'movies': ['movie', 'film', 'cinema', 'pelicula', 'película', 'cine'],
  'docs': ['documentar', 'doku', 'nature', 'history', 'science', 'education', 'wildlife', 'reportage'],
  'music': ['music', 'musik', 'musica', 'música', 'concert', 'musique'],
  'shows': ['entertainment', 'comedy', 'drama', 'series', 'serie', 'reality', 'talk', 'game show', 'quiz', 'soap', 'sitcom', 'lifestyle', 'show', 'unterhaltung'],
};

/// What a guide's own category means, or null when it does not say.
String? programmeKind(String? category) {
  if (category == null) return null;
  final c = category.toLowerCase();
  for (final e in _words.entries) {
    if (e.value.any(c.contains)) return e.key;
  }
  return null;
}

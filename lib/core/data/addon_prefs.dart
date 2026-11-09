import 'dart:convert';
import 'dart:ui' show Color;

import '../sources/stremio.dart';
import '../store.dart';
import 'our_addons.dart';

/// A folder of lists the owner made, shown as a tile on Movies or Series.
class AddonCollection {
  const AddonCollection(this.name, this.kind, this.lists);
  final String name;
  final String kind;

  /// Each list by [listKey].
  final List<String> lists;

  Map<String, Object?> toJson() => {'n': name, 'k': kind, 'l': lists};
  static AddonCollection? fromJson(Object? j) {
    if (j is! Map || j['n'] is! String) return null;
    return AddonCollection(j['n'] as String, '${j['k'] ?? 'movie'}', [for (final x in j['l'] is List ? j['l'] as List : const []) if (x is String) x]);
  }
}

/// One list's lasting name: its addon's id, its type and its id. None of it is secret.
String listKey(Addon a, AddonCatalog c) => '${a.key}|${c.type}|${c.id}';

const homeStyles = {'modern': 'Modern', 'classic': 'Classic', 'grid': 'Grid'};

/// How streams are put in order on a title's page.
const streamSorts = {'addon': 'Addon order', 'quality': 'Best quality first'};

// The parts of Movies and Series that can be turned off, all on at first.
const homeParts = {
  'continue': 'Continue Watching',
  'mylist': 'My List',
  'collections': 'Collections',
  'discover': 'Discover',
  'platforms': 'Platform Streaming',
  'shelves': 'A row for every list',
};

/// Movies and Series settings for the addons' pages, kept as ordinary
/// preferences: none of it is secret.
extension AddonPrefs on Store {
  bool _on(String name, {bool first = true}) => (pref('addons.$name') ?? (first ? '1' : '0')) == '1';
  void _set(String name, bool v) => setPref('addons.$name', v ? '1' : '0');

  bool homeShows(String part) => _on('show.$part');
  void setHomeShows(String part, bool v) => _set('show.$part', v);

  Set<String> get _hidden => (pref('addons.hidden') ?? '').split('\n').where((x) => x.isNotEmpty).toSet();
  bool listShown(Addon a, AddonCatalog c) => !_hidden.contains(listKey(a, c));

  /// A list's button in Discover or Platform Streaming, apart from its row below.
  Set<String> get _tilesHidden => (pref('addons.tiles_hidden') ?? '').split('\n').where((x) => x.isNotEmpty).toSet();
  bool tileShown(Addon a, AddonCatalog c) => !_tilesHidden.contains(listKey(a, c));
  void setTileShown(Addon a, AddonCatalog c, bool v) {
    final h = _tilesHidden;
    v ? h.remove(listKey(a, c)) : h.add(listKey(a, c));
    setPref('addons.tiles_hidden', h.join('\n'));
  }

  /// The owner's own names for lists, by [listKey].
  Map<String, String> get _names {
    try {
      final j = jsonDecode(pref('addons.names') ?? '{}');
      return j is Map ? {for (final e in j.entries) '${e.key}': '${e.value}'} : {};
    } on FormatException {
      return {};
    }
  }

  /// A list's name: the owner's own when given, else the addon's.
  String listName(Addon a, AddonCatalog c) => _names[listKey(a, c)] ?? c.name;

  /// An empty name gives the addon's back.
  void setListName(Addon a, AddonCatalog c, String name) {
    final n = _names;
    final t = name.trim();
    t.isEmpty || t == c.name ? n.remove(listKey(a, c)) : n[listKey(a, c)] = t;
    setPref('addons.names', jsonEncode(n));
  }
  void setListShown(Addon a, AddonCatalog c, bool v) {
    final h = _hidden;
    if (v) {
      h.remove(listKey(a, c));
    } else {
      h.add(listKey(a, c));
    }
    setPref('addons.hidden', h.join('\n'));
  }

  // Posters.
  bool get posterBadges => _on('badges');
  set posterBadges(bool v) => _set('badges', v);
  bool get posterBand => _on('band');
  set posterBand(bool v) => _set('band', v);
  double get posterWidth => (double.tryParse(pref('addons.card_w') ?? '') ?? 168).clamp(120, 240).toDouble();
  set posterWidth(double v) => setPref('addons.card_w', v.round().toString());
  double get posterRadius => (double.tryParse(pref('addons.card_r') ?? '') ?? 12).clamp(0, 24).toDouble();
  set posterRadius(double v) => setPref('addons.card_r', v.round().toString());

  // Continue watching.
  int get continueMost => int.tryParse(pref('addons.cw_most') ?? '') ?? 20;
  set continueMost(int v) => setPref('addons.cw_most', '$v');
  bool get continueThumbs => _on('cw_thumbs');
  set continueThumbs(bool v) => _set('cw_thumbs', v);
  bool get continueNextUp => _on('cw_next');
  set continueNextUp(bool v) => _set('cw_next', v);

  // The page's layout: Modern (the banner), Classic (rows only) or Grid.
  String get homeStyle => homeStyles.containsKey(pref('addons.style')) ? pref('addons.style')! : 'modern';
  set homeStyle(String v) => setPref('addons.style', v);
  bool get landscapePosters => _on('landscape', first: false);
  set landscapePosters(bool v) => _set('landscape', v);
  bool get posterLabels => _on('labels');
  set posterLabels(bool v) => _set('labels', v);
  bool get showAddonName => _on('addon_name', first: false);
  set showAddonName(bool v) => _set('addon_name', v);
  bool get showListType => _on('list_type');
  set showListType(bool v) => _set('list_type', v);
  bool get hideUnreleased => _on('unreleased', first: false);
  set hideUnreleased(bool v) => _set('unreleased', v);

  // The banner: which lists feed it, whether it moves on by itself, and
  // whether its picture fills the whole page behind the rows.
  Set<String> get heroLists => (pref('addons.hero_lists') ?? '').split('\n').where((x) => x.isNotEmpty).toSet();
  void setHeroList(String key, bool on) {
    final h = heroLists;
    if (on) {
      h.add(key);
    } else {
      h.remove(key);
    }
    setPref('addons.hero_lists', h.join('\n'));
  }

  /// Movies & Shows' own accent, or null to keep Vesper's.
  Color? get addonAccent => switch (int.tryParse(pref('addons.accent') ?? '', radix: 16)) { final v? => Color(v), _ => null };
  set addonAccent(Color? c) => setPref('addons.accent', c == null ? '' : c.toARGB32().toRadixString(16));

  /// Pure black behind Movies & Shows, as it opens (best on OLED screens).
  bool get addonBlack => _on('black');
  set addonBlack(bool v) => _set('black', v);

  /// The Home banner: 'changes' from title to title, 'still' on one, or 'off'.
  String get heroMode => _on('hero_off', first: false) ? 'off' : (heroRotates ? 'changes' : 'still');
  set heroMode(String v) {
    _set('hero_off', v == 'off');
    if (v != 'off') heroRotates = v == 'changes';
  }

  bool get heroRotates => _on('hero_rotate');
  set heroRotates(bool v) => _set('hero_rotate', v);
  bool get heroFull => _on('hero_full', first: false);
  set heroFull(bool v) => _set('hero_full', v);

  // The lists' order, by [listKey]; ones not named keep the addons' order after them.
  List<String> get listOrder => (pref('addons.order') ?? '').split('\n').where((x) => x.isNotEmpty).toList();
  set listOrder(List<String> v) => setPref('addons.order', v.join('\n'));

  // Episodes: ratings shown always, never, or only for ones seen; pictures
  // of unseen ones blurred.
  String get episodeRatings => const {'show', 'hide', 'seen'}.contains(pref('addons.ep_ratings')) ? pref('addons.ep_ratings')! : 'show';
  set episodeRatings(String v) => setPref('addons.ep_ratings', v);
  bool get blurUnseen => _on('blur_unseen', first: false);
  set blurUnseen(bool v) => _set('blur_unseen', v);

  // Streams.
  String get streamSort => streamSorts.containsKey(pref('addons.stream_sort')) ? pref('addons.stream_sort')! : 'addon';
  set streamSort(String v) => setPref('addons.stream_sort', v);
  String get streamHide => pref('addons.stream_hide') ?? '';
  set streamHide(String v) => setPref('addons.stream_hide', v.trim());
  bool get streamDetails => _on('stream_details');
  set streamDetails(bool v) => _set('stream_details', v);
  bool get playFirstStream => _on('autoplay', first: false);
  set playFirstStream(bool v) => _set('autoplay', v);

  // The title page.
  bool get detailBackdrop => _on('detail_bg');
  set detailBackdrop(bool v) => _set('detail_bg', v);
  bool get detailCast => _on('detail_cast');
  set detailCast(bool v) => _set('detail_cast', v);
  bool get detailThumbs => _on('detail_thumbs');
  set detailThumbs(bool v) => _set('detail_thumbs', v);
  bool get hideSpoilers => _on('spoilers', first: false);
  set hideSpoilers(bool v) => _set('spoilers', v);

  // Hover cards and trailers: seconds before each opens, zero for never.
  double get hoverDelay => (double.tryParse(pref('addons.hover_s') ?? '') ?? 2.5).clamp(0, 10).toDouble();
  set hoverDelay(double v) => setPref('addons.hover_s', v.toStringAsFixed(1));
  // A new name, so a wait saved before starts off again; Settings turns it back on.
  double get trailerDelay => (double.tryParse(pref('addons.trailer_wait') ?? '') ?? 0).clamp(0, 30).toDouble();
  set trailerDelay(double v) => setPref('addons.trailer_wait', v.toStringAsFixed(1));
  bool get trailerSound => _on('trailer_sound');
  set trailerSound(bool v) => _set('trailer_sound', v);

  // Searches typed on Movies and Series, the last first.
  List<String> get recentSearches => (pref('addons.recent') ?? '').split('\n').where((x) => x.isNotEmpty).toList();
  void addRecentSearch(String q) {
    final list = [q, ...recentSearches.where((x) => x.toLowerCase() != q.toLowerCase())].take(10).toList();
    setPref('addons.recent', list.join('\n'));
  }

  void clearRecentSearches() => setPref('addons.recent', '');

  // An app outside Vesper to play the addons' films and series in, such as VLC.
  String get externalPlayer => pref('addons.external') ?? '';
  set externalPlayer(String v) => setPref('addons.external', v.trim());
  bool get useExternalPlayer => _on('use_external', first: false) && externalPlayer.isNotEmpty;
  set useExternalPlayer(bool v) => _set('use_external', v);

  // Collections.
  List<AddonCollection> get collections {
    try {
      final j = jsonDecode(pref('addons.collections') ?? '[]');
      return [for (final x in j is List ? j : const []) ?AddonCollection.fromJson(x)];
    } on FormatException {
      return const [];
    }
  }

  set collections(List<AddonCollection> v) => setPref('addons.collections', jsonEncode([for (final c in v) c.toJson()]));
}

// Higher is better: 2160 for 4K, then 1080, 720, 480; unknown is zero.
int _quality(AddonStream s) {
  final t = '${s.name} ${s.title}'.toLowerCase();
  if (t.contains('2160') || t.contains('4k') || t.contains('uhd')) return 2160;
  if (t.contains('1080')) return 1080;
  if (t.contains('720')) return 720;
  if (t.contains('480')) return 480;
  return 0;
}

/// The streams as the owner wants them: words to hide taken out, and in
/// addon order or best quality first.
List<FoundStream> arrangeStreams(List<FoundStream> all, {required String sort, required String hide}) {
  final words = hide.toLowerCase().split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
  final kept = [
    for (final f in all)
      if (!words.any('${f.stream.name} ${f.stream.title}'.toLowerCase().contains)) f,
  ];
  if (sort == 'quality') {
    final order = {for (final (i, f) in kept.indexed) f: i};
    kept.sort((a, b) {
      final q = _quality(b.stream).compareTo(_quality(a.stream));
      return q != 0 ? q : order[a]!.compareTo(order[b]!);
    });
  }
  return kept;
}

/// [lists] in the owner's order (Settings, Page layout), the rest after in the addons' order.
List<T> inListOrder<T>(List<T> lists, String Function(T) keyOf, List<String> order) {
  if (order.isEmpty) return lists;
  final at = {for (final (i, k) in order.indexed) k: i};
  final out = [...lists];
  final first = {for (final (i, l) in lists.indexed) keyOf(l): i};
  out.sort((a, b) {
    final x = at[keyOf(a)] ?? order.length + first[keyOf(a)]!;
    final y = at[keyOf(b)] ?? order.length + first[keyOf(b)]!;
    return x.compareTo(y);
  });
  return out;
}

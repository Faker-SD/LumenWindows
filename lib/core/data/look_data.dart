import 'dart:math' as math;

import '../device.dart' show isTv;
import '../knobs.dart';
import '../log.dart';
import 'explore_data.dart';
import '../store.dart';
import 'addon_data.dart' show AddonData;
import 'player_prefs.dart';
import 'later_data.dart';

const uiScalePref = 'ui.scale';
const openOnPref = 'ui.open_on';
const lastScreenPref = 'ui.last_screen';
const clockPref = 'ui.clock';
const densityPref = 'ui.density';
const themePref = 'ui.theme';
const sideLabelsPref = 'ui.side_labels';

/// Lumen's: the menu floating at the foot of the window, as on the phone, in place of the side menu.
const bottomMenuPref = 'ui.bottom_menu';

/// The bottom menu's places in the owner's order, and the ones hidden, as paths a comma apart.
const bottomOrderPref = 'ui.bottom_order';
const bottomHiddenPref = 'ui.bottom_hidden';

/// How the left rail shows (the owner, 2026-12-03): 'hover' opens it with names under the mouse,
/// 'names' keeps it open with names, 'icons' keeps only the icons.
const railOpenPref = 'ui.rail_open';

/// Search, Library and Downloads taken off the left rail; its other places use [bottomHiddenPref].
const railHiddenPref = 'ui.rail_hidden';

/// Movies' own pages a person put on the left menu. They start at the top of Movies, beside Customize (the
/// owner, 2027-01-01: too many keys on the left); one put here leaves there.
const railMinePref = 'ui.rail_mine';
const moviesOwnPages = ['/watch/library', '/watch/calendar', '/watch/sagas'];

/// Lumen opens over the whole screen, the taskbar too; F, or the window's own key, leaves it.
const startFullPref = 'ui.start_full';
const menuHiddenPref = 'ui.menu_hidden';
const menuOrderPref = 'ui.menu_order';

/// Whether the TV source's own Movies and Series show, in the menu and on
/// Home. Off until turned on: Movies & Shows is where films and shows play
/// (the owner's call, 2026-11-06).
const providerVodPref = 'ui.provider_vod';
const providerVodPaths = {'/movies', '/series'};

/// Settings → Appearance: add-ons off for films, to see Lumen with the TV source's own movies and series only
/// (the owner, 2026-12-23): Movies & Shows leaves the menu, the source's Movies and Series come in.
const moviesAddonsOffPref = 'ui.movies_addons_off';

/// Add-ons off: Movies is Lumen's catalog and spotlight, played from the TV source ('1', the default), or the
/// source's own Movies as the provider has them ('0'). The owner, 2026-12-23.
const moviesLumenRowsPref = 'ui.movies_lumen_rows';
const cleanNamesPref = 'ui.clean_names';
const groupVariantsPref = 'ui.group_variants';
const netAgentPref = 'net.agent';
const detailedLogPref = 'log.detailed';

const scaleLeast = 0.8;
const scaleMost = 1.5;
const scaleStep = 0.05;

/// Below this, in logical pixels, screens stop laying out. Matches the window's minimum.
const fitWidth = 1000.0;
const fitHeight = 704.0;

double snapScale(double k) => (k.clamp(scaleLeast, scaleMost) / scaleStep).round() * scaleStep;

/// [scale], held back on a small window so the app never lays out narrower than
/// the smallest window it was built for. Shrinking is never limited.
double fitScale(double scale, double width, double height) => scale <= 1 ? scale : math.max(1.0, math.min(scale, math.min(width / fitWidth, height / fitHeight)));

/// How much room lists give their rows.
enum Density {
  compact('Compact', 0.8),
  standard('Standard', 1),
  comfortable('Comfortable', 1.15),
  large('Large', 1.3);

  const Density(this.label, this.rows);
  final String label;
  final double rows;
  static Density named(String? n) => values.where((d) => d.name == n).firstOrNull ?? standard;
}

/// Where Vesper opens. `last` picks up on the screen used last.
const openOnChoices = {'home': 'Home', 'live': 'Live', 'guide': 'Guide', 'sports': 'Sports', 'watch': 'Movies & Shows', 'last': 'Last screen'};

/// Screens a launch may land on. Anything else, like a single game page, may
/// have gone by the next launch, so it is never remembered.
const lastScreens = {'/home', '/live', '/guide', '/movies', '/series', '/sports', '/saved', '/recordings', '/multiview', '/settings', '/watch', '/watch/search', '/watch/settings'};

// A Movies & Shows title page comes back too. Its player and stream list hold
// links that go stale, so they never do: the title page they came from opens.
final _watchTitle = RegExp(r'^/watch/title/[a-z]+/[^/]+$');

bool _remembered(String? path) => path != null && (lastScreens.contains(path) || _watchTitle.hasMatch(path));

/// The side menu after the person's hidden items and order. Works on any item
/// type, so the desktop sidebar and the TV rail share it.
List<(String, List<T>)> arrangeNav<T>(List<(String, List<T>)> nav, String Function(T) path, {required Set<String> hidden, required List<String> order}) {
  int at(T item) {
    final i = order.indexOf(path(item));
    return i < 0 ? order.length : i;
  }

  return [
    for (final (group, items) in nav)
      () {
        final kept = [
          for (final (i, item) in items.indexed)
            if (!hidden.contains(path(item))) (i, item),
        ]..sort((a, b) => at(a.$2) != at(b.$2) ? at(a.$2).compareTo(at(b.$2)) : a.$1.compareTo(b.$1));
        return (group, [for (final k in kept) k.$2]);
      }(),
  ].where((g) => g.$2.isNotEmpty).toList();
}

extension LookData on Store {
  double get uiScale => snapScale(double.tryParse(pref(uiScalePref) ?? '') ?? 1);
  void setUiScale(double k) => setPref(uiScalePref, snapScale(k).toStringAsFixed(2));
  void stepUiScale(int by) => setUiScale(uiScale + by * scaleStep);

  /// Home (the IPTV side) on a PC with a TV source unless chosen (the owner's
  /// call, 2026-11-09). On a TV, or with only addons, the last screen, so one
  /// switched off mid-film comes back to it.
  String get openOn => openOnChoices.containsKey(pref(openOnPref)) ? pref(openOnPref)! : (isTv || !hasSource ? 'last' : 'home');

  /// Where this launch lands. Nothing to show yet means Home, which welcomes.
  String startPath() {
    final last = pref(lastScreenPref);
    // With no TV source, only Movies & Shows has anything to show. With addons it
    // is where Vesper opens, unless Open on names another place.
    if (!hasSource) {
      if (openOn == 'watch') return '/watch';
      if (openOn != 'last') return '/home';
      if (last != null && last.startsWith('/watch')) return last;
      return watchAddons().isNotEmpty ? '/watch' : '/home';
    }
    if (openOn != 'last') return '/$openOn';
    return _remembered(last) ? last! : '/home';
  }

  /// Written straight through: the route changing already redraws everything.
  void noteScreen(String path) {
    // With no TV source, the welcome and Settings never take the place of a
    // Movies & Shows page, so the next launch opens there again.
    if (!hasSource && !path.startsWith('/watch') && (pref(lastScreenPref)?.startsWith('/watch') ?? false)) return;
    if (_remembered(path)) later.putPref(lastScreenPref, path);
  }

  bool get clock24 => pref(clockPref) == '24';
  Density get density => Density.named(pref(densityPref));
  bool get sideLabels => pref(sideLabelsPref) != '0';
  bool get bottomMenu => !isTv && pref(bottomMenuPref) == '1';

  /// The menu as a thin rail of icons on the left, its names sliding out under the mouse (the owner, 2026-12-02).
  /// The default too, as the owner keeps it (2026-12-21): what someone new sees.
  Set<String> get railMine => {for (final x in (pref(railMinePref) ?? '').split(',')) if (moviesOwnPages.contains(x)) x};
  void setRailMine(String page, bool on) => setPref(railMinePref, (on ? {...railMine, page} : railMine.difference({page})).join(','));
  bool get railMenu => !isTv && (pref(bottomMenuPref) ?? '2') == '2';

  /// Icons only unless another is chosen, as the owner keeps it (2026-12-21): what someone new sees.
  String get railOpen => switch (pref(railOpenPref)) { 'names' => 'names', 'hover' => 'hover', _ => 'icons' };

  Set<String> get menuHidden => (pref(menuHiddenPref) ?? '').split(',').where((s) => s.isNotEmpty).toSet();
  List<String> get menuOrder => (pref(menuOrderPref) ?? '').split(',').where((s) => s.isNotEmpty).toList();

  bool get moviesAddonsOff => pref(moviesAddonsOffPref) == '1';
  bool get moviesLumenRows => pref(moviesLumenRowsPref) != '0';

  /// The IPTV's own Movies and Series, on or off by themselves, whatever the add-ons (the owner, 2026-12-23: both
  /// on, both off, or one of the two).
  bool get showProviderVod => pref(providerVodPref) == '1';

  /// On: in the menu again too, even where the person had hidden them before.
  void setProviderVod(bool on) {
    setPref(providerVodPref, on ? '1' : '0');
    if (on && menuHidden.intersection(providerVodPaths).isNotEmpty) setPref(menuHiddenPref, menuHidden.difference(providerVodPaths).join(','));
  }

  /// Places the person hid themselves, leaving out Movies and Series while
  /// those are off, since showing them again goes through their own setting.
  Set<String> get menuHiddenByPerson => showProviderVod ? menuHidden : menuHidden.difference(providerVodPaths);

  /// Everything left out of the menu: the person's hidden places, and Movies
  /// and Series while those are off.
  /// With add-ons off: Lumen's catalog as Movies, or the source's own Movies, one of the two (the owner, 2026-12-23).
  Set<String> get menuLeftOut {
    final provider = moviesAddonsOff ? !moviesLumenRows : showProviderVod;
    return {...provider ? menuHidden : {...menuHidden, ...providerVodPaths}, if (moviesAddonsOff && !moviesLumenRows) '/watch'};
  }

  void setMenuShown(String path, bool shown) {
    final h = menuHidden;
    shown ? h.remove(path) : h.add(path);
    setPref(menuHiddenPref, h.join(','));
  }

  /// Moves a place by [by] steps within [paths], which is the list in its current order.
  void moveMenu(List<String> paths, int from, int by) {
    final to = from + by;
    if (to < 0 || to >= paths.length) return;
    final next = paths.toList();
    next.insert(to, next.removeAt(from));
    setPref(menuOrderPref, [...next, ...menuOrder.where((p) => !next.contains(p))].join(','));
  }

  void resetMenu() {
    setPref(menuHiddenPref, '');
    setPref(menuOrderPref, '');
    setPref(sideLabelsPref, '1');
  }

  String? get userAgentPref => (pref(netAgentPref) ?? '').trim().isEmpty ? null : pref(netAgentPref)!.trim();

  /// Brings everything read below the Store in line with the preferences.
  /// Cheap, so anything that may have written a preference can call it.
  void syncKnobs() {
    netAgent = userAgentPref;
    vlog.detailed = pref(detailedLogPref) == '1';
    channelNameColumn = pref(cleanNamesPref) == '0' ? 'i.name' : 'i.title';
    groupVariants = pref(groupVariantsPref) == '1';
    videoOutput = decodeMode.output;
    videoHwdec = decodeMode.hwdec;
    videoSimple = simpleRendering;
    videoSmooth = pref(smoothPref) == '1';
    readGroupCountries(pref(groupCountryPref));
  }
}

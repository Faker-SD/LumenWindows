import 'dart:convert';
import 'dart:ui' show Color;

import '../store.dart';
import 'addon_data.dart';

/// Movies & Shows' own accent choices, after Nuvio's set.
enum WAccent {
  white('White', Color(0xFFF5F5F5)),
  crimson('Crimson', Color(0xFFE53935)),
  ocean('Ocean', Color(0xFF1E88E5)),
  violet('Violet', Color(0xFF8E24AA)),
  emerald('Emerald', Color(0xFF43A047)),
  amber('Amber', Color(0xFFFB8C00)),
  rose('Rose', Color(0xFFD81B60));

  const WAccent(this.label, this.color);
  final String label;
  final Color color;

  /// Dark words on a light accent, white on the rest.
  Color get onColor => color.computeLuminance() > 0.45 ? const Color(0xFF111111) : const Color(0xFFFFFFFF);
}

enum WBanner {
  changes('Changes'),
  still('Still'),
  off('Off');

  const WBanner(this.label);
  final String label;
}

enum WPosterSize {
  small('Small', 0.82),
  medium('Medium', 1),
  large('Large', 1.22);

  const WPosterSize(this.label, this.scale);
  final String label;
  final double scale;
}

enum WCorners {
  square('Square', 0),
  soft('Soft', 6),
  round('Round', 12);

  const WCorners(this.label, this.radius);
  final String label;
  final double radius;
}

/// How long the pointer rests on a poster before its hover card grows, unless
/// the profile chose otherwise. Tier 2: 1.5 s since 2026-11-09, the owner
/// finding 0.15 s and then 0.5 s far too quick for the first card. A profile
/// with either saved gets this too, as each was a default once. 3 s since 2026-12-21 (the owner: a card opened
/// as the pointer only passed over), 1.5 s saved counting as the old default.
const watchHoverDefault = Duration(milliseconds: 3000);

/// Once a card is open, how long the next poster waits for its own, so
/// moving along a row stays quick after the first one.
const watchHoverNext = Duration(milliseconds: 150);

/// How Movies & Shows looks for one profile. See Settings, Look.
class WatchLook {
  const WatchLook({
    this.accent = WAccent.white,
    this.pureBlack = true,
    this.banner = WBanner.changes,
    this.posters = WPosterSize.medium,
    this.names = true,
    this.hoverAfter = watchHoverDefault,
    this.corners = WCorners.round,
  });
  final WAccent accent;
  final bool pureBlack;
  final WBanner banner;
  final WPosterSize posters;
  final bool names;

  /// Zero means the info card on hover is off.
  final Duration hoverAfter;
  final WCorners corners;

  Color get background => pureBlack ? const Color(0xFF000000) : const Color(0xFF0D0D0D);
  double get posterRadius => corners.radius;
  double posterWidth({required bool tv}) => ((tv ? 150 : 176) * posters.scale).roundToDouble();

  WatchLook copyWith({WAccent? accent, bool? pureBlack, WBanner? banner, WPosterSize? posters, bool? names, Duration? hoverAfter, WCorners? corners}) => WatchLook(
    accent: accent ?? this.accent,
    pureBlack: pureBlack ?? this.pureBlack,
    banner: banner ?? this.banner,
    posters: posters ?? this.posters,
    names: names ?? this.names,
    hoverAfter: hoverAfter ?? this.hoverAfter,
    corners: corners ?? this.corners,
  );

  Map<String, Object> toJson() => {
    'accent': accent.name,
    // its own key since 2026-12-21, when black became the default (the owner: Movies wasn't black as the rest)
    'black2': pureBlack,
    'banner': banner.name,
    'posters': posters.name,
    'names': names,
    'hover': hoverAfter.inMilliseconds,
    'corners': corners.name,
  };

  static WatchLook fromJson(Object? j) {
    if (j is! Map) return const WatchLook();
    T pick<T extends Enum>(List<T> all, Object? v, T or) => all.where((e) => e.name == v).firstOrNull ?? or;
    final hover = j['hover'];
    return WatchLook(
      accent: pick(WAccent.values, j['accent'], WAccent.white),
      pureBlack: j['black2'] is bool ? j['black2'] as bool : true,
      banner: pick(WBanner.values, j['banner'], WBanner.changes),
      posters: pick(WPosterSize.values, j['posters'], WPosterSize.medium),
      names: j['names'] != false,
      hoverAfter: hover is int && hover >= 0 && hover <= 5000 && hover != 150 && hover != 500 && hover != 1500 ? Duration(milliseconds: hover) : watchHoverDefault,
      corners: pick(WCorners.values, j['corners'], WCorners.round),
    );
  }
}

const _lookPref = 'watch.look';

extension WatchLookData on Store {
  WatchLook get watchLook {
    final raw = watchPref(_lookPref);
    if (raw == null) return const WatchLook();
    try {
      return WatchLook.fromJson(jsonDecode(raw));
    } catch (_) {
      return const WatchLook();
    }
  }

  void setWatchLook(WatchLook l) => setWatchPref(_lookPref, jsonEncode(l.toJson()));
}

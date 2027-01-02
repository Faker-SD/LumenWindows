import '../store.dart';
import 'player_prefs.dart';
import 'later_data.dart';

// How subtitles look, as saved on the Playback page and in the Movies & Shows
// player's Style tab. One reading for both, so a change in either shows in the
// other, and the live player draws them the same way. The colors themselves
// are in ui/look.dart; this file keeps their names.

/// How thick the outline around the letters is.
enum SubtitleEdge {
  none('None', 0),
  thin('Thin', 1),
  medium('Medium', 2),
  thick('Thick', 3);

  const SubtitleEdge(this.label, this.width);
  final String label;

  /// In logical pixels at the picture's own size.
  final double width;
  static SubtitleEdge? named(String? n) => values.where((e) => e.name == n).firstOrNull;
}

/// Which font subtitles are drawn in. The faces themselves are in
/// ui/subtitle_look.dart; this keeps their names.
enum SubtitleFont {
  standard('Standard'),
  easy('Easy to read'),
  clean('Clean'),
  classic('Classic'),
  anime('Anime');

  const SubtitleFont(this.label);
  final String label;
  static SubtitleFont? named(String? n) => values.where((e) => e.name == n).firstOrNull;
}

/// The font subtitles start in.
const defaultSubtitleFont = SubtitleFont.easy;

/// How dark the box behind the text is, in percent. 0 is no box.
const subtitleBoxLevels = [0, 25, 50, 75];

/// The Style tab's sizes, on the Playback page's scale.
const subtitleSizeNames = {'S': 28, 'M': 32, 'L': 40, 'XL': 48};

/// The highest the position goes, in percent: 100 is the bottom edge.
const subtitlePositionMost = 100;

/// One press of a remote's arrow on the position slider.
const subtitlePositionStep = 2;

/// "Bottom", "80%".
String subtitlePositionName(int p) => p >= subtitlePositionMost ? 'Bottom' : '$p%';

/// The size name nearest [size], so one is always lit.
String subtitleSizeName(int size) {
  var best = subtitleSizeNames.keys.first;
  for (final e in subtitleSizeNames.entries) {
    if ((e.value - size).abs() < (subtitleSizeNames[best]! - size).abs()) best = e.key;
  }
  return best;
}

/// Every setting the Style tab's Reset puts back. The language and whether
/// subtitles come on are not part of how they look.
const subtitleStylePrefs = [subtitleColorPref, subtitleOutlinePref, subtitleEdgePref, subtitleBoxPref, subtitleBackPref, subtitleSizePref, subtitlePositionPref, subtitleFontPref, subtitleAnimeFontPref];

/// One reading of how subtitles look.
class SubtitleStyle {
  const SubtitleStyle({
    this.color = 'White',
    this.outline = 'Black',
    this.edge = SubtitleEdge.medium,
    this.box = 0,
    this.size = defaultSubtitleSize,
    this.position = subtitlePositionMost,
    this.font = defaultSubtitleFont,
    this.animeFont = true,
  });

  /// The font chosen. Anime may draw in its own; see [forTitle].
  final SubtitleFont font;

  /// Anime draws in the Anime font, whatever [font] is.
  final bool animeFont;

  /// Names in `subtitleColors` and `subtitleOutlines`.
  final String color;
  final String outline;
  final SubtitleEdge edge;

  /// Percent, from [subtitleBoxLevels].
  final int box;
  final int size;

  /// From [subtitlePositionLeast] up to [subtitlePositionMost], the bottom edge.
  final int position;

  SubtitleStyle withPosition(int p) => _with(position: p.clamp(subtitlePositionLeast, subtitlePositionMost));

  /// The font this title draws in: anime's own when [anime] and that is on.
  SubtitleFont fontFor({required bool anime}) => anime && animeFont ? SubtitleFont.anime : font;

  /// This style as a title draws it, with [fontFor] as its font.
  SubtitleStyle forTitle({required bool anime}) => _with(font: fontFor(anime: anime));

  SubtitleStyle _with({int? position, SubtitleFont? font}) =>
      SubtitleStyle(color: color, outline: outline, edge: edge, box: box, size: size, position: position ?? this.position, font: font ?? this.font, animeFont: animeFont);
}

extension SubtitleData on Store {
  /// Settings saved before outline and box were separate still read: Outline
  /// was a medium outline with no box, and either box a 75% box with none.
  SubtitleStyle get subtitleStyle {
    final old = pref(subtitleBackPref);
    final boxed = old == 'shaded' || old == 'solid';
    final box = int.tryParse(pref(subtitleBoxPref) ?? '');
    final at = int.tryParse(pref(subtitlePositionPref) ?? '') ?? subtitlePositionMost;
    return SubtitleStyle(
      color: pref(subtitleColorPref) ?? 'White',
      outline: pref(subtitleOutlinePref) ?? 'Black',
      edge: SubtitleEdge.named(pref(subtitleEdgePref)) ?? (boxed ? SubtitleEdge.none : SubtitleEdge.medium),
      box: (box ?? (boxed ? 75 : 0)).clamp(0, 100),
      size: int.tryParse(pref(subtitleSizePref) ?? '') ?? defaultSubtitleSize,
      position: at.clamp(subtitlePositionLeast, subtitlePositionMost),
      font: SubtitleFont.named(pref(subtitleFontPref)) ?? defaultSubtitleFont,
      animeFont: pref(subtitleAnimeFontPref) != '0',
    );
  }

  void resetSubtitleStyle() {
    for (final name in subtitleStylePrefs) {
      later.dropPref(name);
      db.execute('DELETE FROM pref WHERE name = ?', [name]);
    }
    changed();
  }
}

import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';

import '../core/data/source_data.dart';
import '../core/device.dart';
import '../core/store.dart';
import 'net_image.dart';

export 'picker.dart';

/// One family of neutral grays on true black, the way a dark screen shows a
/// film. Color is rare, so when it appears it means something.
class Ink0 {
  static const bg = Color(0xFF05060A);

  // Surfaces are sheets of white light, not gray paint, so the glow behind the
  // window shows through every one of them for no blur cost.
  static const panel = Color(0x17FFFFFF);
  static const raised = Color(0x26FFFFFF);
  static const hover = Color(0x36FFFFFF);
  static const line = Color(0x1AFFFFFF);
  static const edge = Color(0x14FFFFFF);

  // Floating things that must hide what is behind them, like dialogs and menus.
  static const solid = Color(0xFF1B1C22);
  static const solidRaised = Color(0xFF2A2B32);
  static const text = Color(0xFFF5F5F7);
  static const dim = Color(0xFFA1A1A6);
  static const faint = Color(0xFF86868B);
  static const live = Color(0xFFFF453A);
  static const good = Color(0xFF30D158);
  static const glass = Color(0x8C1C1D24);
}

/// One of Vesper's looks. Surfaces and text are sheets of white over the
/// backdrop, so they read on all of these unchanged, and a theme only has to
/// set what they sit on. That keeps `Ink0` const for every screen.
class Tone {
  const Tone(this.name, this.bg, this.solid, this.solidRaised, this.glass, {this.glow = 1, this.spread = 1});
  final String name;
  final Color bg;
  final Color solid;
  final Color solidRaised;
  final Color glass;

  /// How strongly the accent lights the window. Zero leaves true black.
  final double glow;

  /// How far the window's lights stray from the accent's hue. Below one keeps
  /// them close, so gold stays gold and amber rather than turning green.
  final double spread;
}

const tones = {
  // Lumen's own (the owner's ask, 2026-12-02): all black, its cards a dark grey, with the phone's orange.
  'lumen': Tone('Lumen', Color(0xFF000000), Color(0xFF141416), Color(0xFF1E1E22), Color(0x99141416), glow: 0, spread: 0.5),
  // The brand's own: the logo's warm black, lit gold and amber like the sky at dusk.
  'evening': Tone('Evening', Color(0xFF0A0908), Color(0xFF1A1815), Color(0xFF28251F), Color(0x8C1D1A16), glow: 0.85, spread: 0.35),
  'nightfall': Tone('Nightfall', Ink0.bg, Ink0.solid, Ink0.solidRaised, Ink0.glass),
  'black': Tone('True black', Color(0xFF000000), Color(0xFF111113), Color(0xFF1D1D20), Color(0xB30A0A0C), glow: 0),
  'harbor': Tone('Harbor', Color(0xFF08121F), Color(0xFF142233), Color(0xFF1F3045), Color(0x8C14243A), glow: 0.7),
  'moss': Tone('Moss', Color(0xFF0A1410), Color(0xFF16231D), Color(0xFF22332B), Color(0x8C16261F), glow: 0.6),
  'ember': Tone('Hearth', Color(0xFF15100B), Color(0xFF261D16), Color(0xFF362B21), Color(0x8C2A2017), glow: 0.6),
  'plum': Tone('Plum', Color(0xFF130C19), Color(0xFF211729), Color(0xFF30233B), Color(0x8C25192F), glow: 0.7),
};

const defaultTone = 'lumen';
Tone toneFrom(String? pref) => tones[pref] ?? tones[defaultTone]!;

/// Carries the look through the theme, so anything can reach it from a context.
class ToneTheme extends ThemeExtension<ToneTheme> {
  const ToneTheme(this.tone);
  final Tone tone;
  @override
  ToneTheme copyWith({Tone? tone}) => ToneTheme(tone ?? this.tone);
  @override
  ToneTheme lerp(ToneTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// The colors plain subtitles can take.
const subtitleColors = {'White': Color(0xFFFFFFFF), 'Yellow': Color(0xFFFFE54A), 'Green': Color(0xFF7CFC8A), 'Cyan': Color(0xFF7DEBFF), 'Pink': Color(0xFFFF8AD0), 'Orange': Color(0xFFFFAA45)};
const subtitleOutlines = {'Black': Color(0xFF000000), 'Dark grey': Color(0xFF3C3C3C), 'White': Color(0xFFFFFFFF), 'Navy': Color(0xFF0E1F4F)};
const subtitleBox = Color(0xFF000000);

// The same colours as the TV and the phone, in the same order (the owner, 2026-12-23): Lumen's orange first.
const accents = {'Orange': 0xFFFF6A3D, 'Red': 0xFFE5304A, 'Pink': 0xFFEC4899, 'Purple': 0xFF8B5CF6, 'Blue': 0xFF3B82F6, 'Sky blue': 0xFF06B6D4, 'Teal': 0xFF14B8A6, 'Green': 0xFF22C55E, 'Gold': 0xFFF2A100, 'White': 0xFFFFFFFF};
const defaultAccent = 'Orange';

/// The names an older PC kept, read as the colour they were.
const _accentsBefore = {'Lumen orange': 0xFFFF6A3D, 'Lumen blue': 0xFF2F8CFF, 'Graphite': 0xFF98989D};

/// Any darker and the accent stops reading on black.
const minAccentValue = 0.5;

/// Text on an accent fill: black on a light accent such as gold, white on a dark one.
Color onAccent(Color accent) => accent.computeLuminance() > 0.3 ? Ink0.bg : Ink0.text;

String hexOf(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// A color from typed text, with or without the leading #.
Color? parseHex(String text) {
  final t = text.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(t)) return null;
  return Color(0xFF000000 | int.parse(t, radix: 16));
}

/// The saved accent: a preset's name or any #RRGGBB. Anything else is the default.
Color accentFrom(String? pref) {
  final c = pref == null ? null : (accents[pref] ?? _accentsBefore[pref]) != null ? Color((accents[pref] ?? _accentsBefore[pref])!) : parseHex(pref);
  if (c == null) return Color(accents[defaultAccent]!);
  final hsv = HSVColor.fromColor(c);
  return hsv.value < minAccentValue ? hsv.withValue(minAccentValue).toColor() : c;
}

/// Programme kinds in the Guide, shown only when Colorful is on.
const guideTints = {
  'sports': Color(0xFF2F6BD8),
  'news': Color(0xFF23A08A),
  'movies': Color(0xFF7B57D6),
  'kids': Color(0xFFD15A9B),
  'docs': Color(0xFF7D8896),
  'shows': Color(0xFF45A85C),
  'music': Color(0xFFB54CC4),
};

/// The small mark that tells one source's channels from another's. Stored by name.
const sourceMarks = {'Orange': 0xFFFF9F0A, 'Purple': 0xFFBF5AF2, 'Blue': 0xFF0A84FF, 'Mint': 0xFF66D4CF, 'Pink': 0xFFFF375F, 'Green': 0xFF30D158, 'Yellow': 0xFFFFD60A, 'Graphite': 0xFF98989D};

const sourceIcons = {'tv': Icons.tv_rounded, 'antenna': Icons.settings_input_antenna_rounded, 'globe': Icons.public_rounded, 'star': Icons.star_rounded, 'sports': Icons.emoji_events_rounded, 'film': Icons.movie_rounded};

/// Segoe UI on Windows. Anywhere else the system's own font, since a TV or a
/// box has no Segoe, and Segoe's tight spacing crowds a wider font into overlaps.
final String? uiFont = Platform.isWindows ? 'Segoe UI Variable Display' : null;
final List<String>? _fallbackFonts = Platform.isWindows ? const ['Segoe UI'] : null;

/// A TV draws everything on a canvas this tall, however the box reports itself.
/// At 1080p one unit is 1.6 pixels, so body type reads from 3 metres and every
/// screen grows together, without a line of its layout changing.
const tvCanvasHeight = 675.0;

/// Kept clear of the panel's edge on a TV, for sets that crop the picture. About
/// 4% each side. Only backgrounds and video go past it.
const tvSafe = EdgeInsets.symmetric(horizontal: 48, vertical: 27);

/// Inside a scrolling list, so what is focused at its edge keeps its rim.
EdgeInsets get tvListPad => isTv ? const EdgeInsets.all(6) : EdgeInsets.zero;

/// A page's lists run on to the screen's edge on a TV, under the bar, rather
/// than stopping dead at the safe margin.
Clip get tvClip => isTv ? Clip.none : Clip.hardEdge;

/// Quick but never abrupt. Things settle rather than stop.
const ease = Cubic(0.32, 0.72, 0, 1);
const quick = Duration(milliseconds: 180);
const glide = Duration(milliseconds: 320);

/// What a press changes. Anything slower reads as the click arriving late.
const snap = Duration(milliseconds: 70);

/// A marker moving to what was picked.
const slide = Duration(milliseconds: 130);

/// [d], or nothing when the system asks for less motion.
Duration motion(BuildContext c, Duration d) => MediaQuery.disableAnimationsOf(c) ? Duration.zero : d;

const pageIn = Duration(milliseconds: 100);

/// New content firming up as it arrives. Give it a key that changes with what it
/// shows. Panels are see-through, so a cross-fade or a route transition would show
/// the old content through the new. This lets the old go at once.
class PageEnter extends StatelessWidget {
  const PageEnter({super.key, required this.child});
  final Widget child;
  // shown at once, no fade up from dim: going to Movies or Live TV flashed dark first (the owner, 2026-12-21)
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: child);
}

/// Slides a panel in from the side the first time it is shown.
class SlideIn extends StatelessWidget {
  const SlideIn({super.key, required this.child, this.from = 36});
  final Widget child;
  final double from;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motion(context, glide),
    curve: ease,
    child: child,
    builder: (_, t, c) => Opacity(opacity: t.clamp(0, 1), child: Transform.translate(offset: Offset(from * (1 - t), 0), child: c)),
  );
}

/// The app's colour as the theme last set it, for parts drawn without a context at hand (the owner, 2026-12-22:
/// the menus and Sports stayed orange when the colour changed). [BuildContext.accent] where there is one.
Color accentNow = const Color(0xFFFF6A3D);

ThemeData buildTheme(Color accent, {Tone? tone}) {
  accentNow = accent;
  final look = tone ?? tones[defaultTone]!;
  final base = ThemeData.dark(useMaterial3: true);
  final rounded = squircle(22);
  // Material draws focus as a faint wash. Across a room it needs a clear edge.
  WidgetStateProperty<BorderSide?>? rim(double width) => !isTv ? null : WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? BorderSide(color: Ink0.text, width: width) : null);
  final wash = !isTv ? null : WidgetStateProperty.resolveWith<Color?>((s) => s.contains(WidgetState.focused) ? Ink0.hover : Colors.transparent);
  return base.copyWith(
    extensions: [ToneTheme(look)],
    scaffoldBackgroundColor: look.bg,
    colorScheme: base.colorScheme.copyWith(primary: accent, surface: look.solid, onSurface: Ink0.text, surfaceContainerHighest: look.solidRaised),
    textTheme: base.textTheme.apply(fontFamily: uiFont, fontFamilyFallback: _fallbackFonts, bodyColor: Ink0.text, displayColor: Ink0.text),
    dividerColor: Ink0.line,
    dividerTheme: const DividerThemeData(color: Ink0.line, thickness: 0.5, space: 0.5),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Ink0.text.withValues(alpha: 0.06),
    focusColor: isTv ? Ink0.text.withValues(alpha: 0.2) : accent.withValues(alpha: 0.2),
    dialogTheme: DialogThemeData(backgroundColor: look.solid, surfaceTintColor: Colors.transparent, shape: rounded, barrierColor: look.bg.withValues(alpha: 0.55), elevation: 0, alignment: Alignment.topCenter, insetPadding: const EdgeInsets.fromLTRB(40, 96, 40, 24)),
    popupMenuTheme: PopupMenuThemeData(
      color: look.solidRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: look.bg,
      shape: squircle(14),
      textStyle: ts(14.5),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: look.solidRaised, borderRadius: BorderRadius.circular(8)),
      textStyle: ts(12.5),
      waitDuration: const Duration(milliseconds: 500),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: look.solidRaised,
      contentTextStyle: ts(14.5),
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(Ink0.text.withValues(alpha: 0.28)),
      crossAxisMargin: 2,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Ink0.panel,
      hintStyle: ts(15, c: Ink0.faint),
      border: const FieldBorder(),
      focusedBorder: FieldBorder(side: BorderSide(color: accent, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: accent, selectionColor: accent.withValues(alpha: 0.35)),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: Ink0.text,
      inactiveTrackColor: Ink0.text.withValues(alpha: 0.24),
      thumbColor: Colors.white,
      overlayShape: SliderComponentShape.noOverlay,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Ink0.good : Ink0.hover),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => isTv && s.contains(WidgetState.focused) ? Ink0.text : Colors.transparent),
      trackOutlineWidth: WidgetStateProperty.resolveWith((s) => isTv && s.contains(WidgetState.focused) ? 3 : null),
      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accent, overlayColor: Colors.transparent, shape: const StadiumBorder()).copyWith(side: rim(2.5), backgroundColor: wash)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Ink0.dim, hoverColor: Ink0.text.withValues(alpha: 0.08), highlightColor: Colors.transparent).copyWith(side: rim(2.5), backgroundColor: wash)),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(), TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
  );
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child}) : super(notifier: store);
}

extension Ctx on BuildContext {
  Store get store => dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  Store get storeOnce => getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  Color get accent => Theme.of(this).colorScheme.primary;
  Tone get tone => Theme.of(this).extension<ToneTheme>()?.tone ?? tones[defaultTone]!;
}

const tabular = [FontFeature.tabularFigures()];

/// How times read everywhere, from the Clock setting. `clock` has no context
/// and is called from every screen, so the app sets this once as it builds.
bool clockHours24 = false;

/// How much room lists give their rows, from the Density setting. Set like [clockHours24].
double rowScale = 1;

String clock(int s) {
  final t = DateTime.fromMillisecondsSinceEpoch(s * 1000);
  if (clockHours24) return '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${'${t.minute}'.padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

String left(int seconds) {
  final m = (seconds / 60).ceil();
  return m < 60 ? '$m min' : '${m ~/ 60} hr ${m % 60} min';
}

// Large type sits tighter and small type looser, which keeps every size crisp.
double _track(double size) => Platform.isWindows ? (size >= 30 ? -0.7 : (size >= 20 ? -0.4 : (size >= 15 ? -0.15 : 0))) : (size >= 30 ? -0.3 : 0);

TextStyle ts(double size, {FontWeight w = FontWeight.w400, Color c = Ink0.text}) => TextStyle(
  fontFamily: uiFont,
  fontFamilyFallback: _fallbackFonts,
  fontSize: size,
  fontWeight: w,
  color: c,
  letterSpacing: _track(size),
  fontFeatures: tabular,
);

/// A text box's rounded edge. Flutter puts a floating label on the line of an
/// outline border, half outside the box, so this one is not an outline to it,
/// and the label stays inside the filled box above the text.
class FieldBorder extends InputBorder {
  const FieldBorder({BorderSide side = BorderSide.none, this.radius = 11}) : super(borderSide: side);
  final double radius;

  @override
  bool get isOutline => false;

  @override
  FieldBorder copyWith({BorderSide? borderSide}) => FieldBorder(side: borderSide ?? this.borderSide, radius: radius);

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  FieldBorder scale(double t) => FieldBorder(side: borderSide.scale(t), radius: radius * t);

  RRect _shape(Rect rect) => RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_shape(rect).deflate(borderSide.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_shape(rect));

  @override
  void paint(Canvas canvas, Rect rect, {double? gapStart, double gapExtent = 0, double gapPercentage = 0, TextDirection? textDirection}) {
    if (borderSide.style == BorderStyle.none || borderSide.width == 0) return;
    canvas.drawRRect(_shape(rect).deflate(borderSide.width / 2), borderSide.toPaint());
  }

  @override
  bool operator ==(Object other) => other is FieldBorder && other.borderSide == borderSide && other.radius == radius;

  @override
  int get hashCode => Object.hash(borderSide, radius);
}

/// The big title that opens a page.
TextStyle get titleStyle => ts(34, w: FontWeight.w700);

/// A superellipse is a real path on every paint and clip, more than a weak TV
/// GPU should pay for each tile, so a TV gets plain rounded corners.
ShapeBorder squircle(double r, {BorderSide side = BorderSide.none}) => isTv ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: side) : RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r), side: side);

/// The clip that goes with [squircle].
class Clip0 extends StatelessWidget {
  const Clip0({super.key, required this.radius, required this.child});
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) => isTv ? ClipRRect(borderRadius: BorderRadius.circular(radius), child: child) : ClipRSuperellipse(borderRadius: BorderRadius.circular(radius), child: child);
}

/// Frosted glass with a thin bright edge, where light would catch the rim. Kept
/// to things floating over content, since each one samples what is behind it.
class Glass0 extends StatelessWidget {
  const Glass0({super.key, required this.child, this.radius = 20, this.tint = Ink0.glass, this.blur = 26, this.rim = true, this.liquid = false});
  final Widget child;
  final double radius;
  final Color tint;
  final double blur;
  final bool rim;

  /// With [blur] at zero nothing is sampled. For glass that sits only on the
  /// window's backdrop, where a live blur would cost a lot and show nothing.

  /// A thick pane: lit from above, brighter at the edge, and lifted off the
  /// picture by its shadow. For the one thing floating over a film.
  final bool liquid;

  static const _sheen = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x2EFFFFFF), Color(0x0FFFFFFF), Color(0x05FFFFFF), Color(0x14FFFFFF)], stops: [0, 0.24, 0.72, 1]);
  static const _lifted = [BoxShadow(color: Color(0x4D000000), blurRadius: 30, offset: Offset(0, 6))];

  // A blur alone turns gray. Lifting saturation lets what is behind glow through.
  static const _richer = ColorFilter.matrix([1.45, -0.4, -0.05, 0, 0, -0.12, 1.17, -0.05, 0, 0, -0.12, -0.4, 1.52, 0, 0, 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) {
    final tint = this.tint == Ink0.glass ? context.tone.glass : this.tint;
    // A live blur is the most expensive thing a TV box can be asked for, so it
    // keeps the tint, deeper so text still reads, and the rim.
    if (isTv) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: CustomPaint(
          foregroundPainter: rim ? _Rim(radius, bright: liquid) : null,
          child: ColoredBox(color: tint.withValues(alpha: tint.a < 0.9 ? 0.9 : tint.a), child: child),
        ),
      );
    }
    final sheet = CustomPaint(
      foregroundPainter: rim ? _Rim(radius, bright: liquid) : null,
      child: ColoredBox(color: tint, child: liquid ? DecoratedBox(decoration: const BoxDecoration(gradient: _sheen), child: child) : child),
    );
    final pane = ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: blur == 0 ? sheet : BackdropFilter(filter: ImageFilter.compose(outer: _richer, inner: ImageFilter.blur(sigmaX: blur, sigmaY: blur)), child: sheet),
    );
    return liquid ? DecoratedBox(decoration: ShapeDecoration(shape: squircle(radius), shadows: _lifted), child: pane) : pane;
  }
}

class _Rim extends CustomPainter {
  const _Rim(this.radius, {this.bright = false});
  final double radius;
  final bool bright;

  static const _soft = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0x59FFFFFF), Color(0x0FFFFFFF), Color(0x26FFFFFF)], stops: [0, 0.55, 1]);
  static const _hard = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99FFFFFF), Color(0x1FFFFFFF), Color(0x47FFFFFF)], stops: [0, 0.5, 1]);

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final path = squircle(radius).getOuterPath(box.deflate(0.5));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = (bright ? _hard : _soft).createShader(box));
    // Light caught just inside the edge, the way thick glass holds it.
    if (bright) {
      canvas.drawPath(squircle(radius - 1.5).getOuterPath(box.deflate(2)), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x0DFFFFFF));
    }
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.bright != bright;
}

/// One column of a page. Side by side they read as separate things, however
/// little their contents differ.
class Pane0 extends StatelessWidget {
  const Pane0({super.key, required this.child, this.pad = EdgeInsets.zero, this.radius = 20});
  final Widget child;
  final EdgeInsets pad;
  final double radius;

  static const _fill = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x12FFFFFF), Color(0x09FFFFFF)]);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(gradient: _fill, shape: squircle(radius, side: const BorderSide(color: Ink0.line, width: 0.5))),
    child: Clip0(radius: radius, child: Padding(padding: pad, child: child)),
  );
}

/// A surface that answers the pointer: it brightens on hover and gives slightly
/// when pressed. A keyboard or remote gets a clear ring instead.
class Card0 extends StatefulWidget {
  const Card0({super.key, required this.child, this.onTap, this.onDoubleTap, this.pad = const EdgeInsets.all(16), this.color = Ink0.panel, this.radius = 16, this.hoverColor, this.focusNode, this.autofocus = false, this.onFocus, this.edge, this.instant = false});
  final Widget child;

  /// A mouse acts on the press rather than the release, as a window's own tabs
  /// do. For choosing and moving around. Not for anything that can't be undone,
  /// or anything in a row that drags, where a press may be the start of a drag.
  final bool instant;

  /// A thin outline, for the row that is picked.
  final Color? edge;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final EdgeInsets pad;
  final Color color;
  final double radius;
  final Color? hoverColor;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Told when focus arrives or leaves, for a screen that follows it.
  final ValueChanged<bool>? onFocus;
  @override
  State<Card0> createState() => _Card0State();
}

class _Card0State extends State<Card0> {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  bool _acted = false;
  DateTime? _lastTap;

  static const _twiceWithin = Duration(milliseconds: 300);

  // Counted here rather than by a double tap detector, which holds every single
  // click back to see if a second one follows.
  void _act() {
    final now = DateTime.now();
    final last = _lastTap;
    if (widget.onDoubleTap != null && last != null && now.difference(last) < _twiceWithin) {
      _lastTap = null;
      widget.onDoubleTap!();
      return;
    }
    _lastTap = now;
    widget.onTap?.call();
  }

  // Read from the pointer itself. A tap inside a list reports its press late.
  void _pressed(PointerDownEvent e) {
    _acted = false;
    if (widget.onTap == null || e.buttons != kPrimaryButton) return;
    setState(() => _down = true);
    if (widget.instant && e.kind == PointerDeviceKind.mouse) {
      _acted = true;
      _act();
    }
  }

  void _lifted() {
    if (mounted && _down) setState(() => _down = false);
  }

  void _focusMoved(bool v) {
    setState(() => _focus = v);
    widget.onFocus?.call(v);
  }

  void _tapped() {
    if (_acted) {
      _acted = false;
    } else {
      _act();
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.onTap != null;
    final bright = widget.hoverColor ?? (widget.color == Ink0.panel ? Ink0.raised : Color.alphaBlend(Ink0.text.withValues(alpha: 0.08), widget.color));
    final hot = isTv && _focus;
    final solid = widget.color.computeLuminance() > 0.7 && widget.color.a > 0.9;
    // Opaque when lit, so the glow stays outside it and dim text keeps its contrast.
    final fill = !hot ? (_hover && live ? bright : widget.color) : (solid ? widget.color : Ink0.solidRaised);
    return FocusableActionDetector(
      enabled: live,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: live ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      // A remote has no other way to tell where it is, so focus always shows,
      // even when a page gives it to a button while opening.
      onFocusChange: isTv && live ? _focusMoved : null,
      onShowFocusHighlight: isTv ? null : _focusMoved,
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
      child: Listener(
        onPointerDown: _pressed,
        onPointerUp: (_) => _lifted(),
        onPointerCancel: (_) => _lifted(),
        child: GestureDetector(
        onTap: live ? _tapped : null,
        child: AnimatedScale(
          scale: _down ? 0.98 : (hot ? 1.02 : 1),
          duration: snap,
          curve: ease,
          child: AnimatedContainer(
            duration: snap,
            curve: ease,
            padding: widget.pad,
            decoration: ShapeDecoration(
              color: fill,
              shadows: hot ? [BoxShadow(color: Ink0.text.withValues(alpha: 0.22), blurRadius: 18)] : null,
              // White on white would not show, so a white button takes the accent.
              shape: squircle(widget.radius, side: hot ? BorderSide(color: solid ? context.accent : Ink0.text, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside) : (_focus ? BorderSide(color: context.accent, width: 2, strokeAlign: BorderSide.strokeAlignOutside) : BorderSide(color: widget.edge ?? (widget.color == Ink0.panel ? Ink0.edge : Colors.transparent), width: widget.edge == null ? 0.5 : 1))),
            ),
            child: widget.child,
          ),
        ),
        ),
      ),
    );
  }
}

/// Marks content already sitting on a raised plate, so what is inside steps up one shade.
class OnPlate extends InheritedWidget {
  const OnPlate({super.key, required super.child});
  static bool of(BuildContext c) => c.getInheritedWidgetOfExactType<OnPlate>() != null;
  @override
  bool updateShouldNotify(OnPlate oldWidget) => false;
}

/// A filter or toggle. When on it turns white, the strongest thing on a dark page.
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.on = false, this.onTap, this.icon, this.note});
  final String label;

  /// Quieter text after the label, such as a count.
  final String? note;
  final bool on;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    // a chosen chip in the accent (the owner, 2026-12-06: orange where it was white)
    final fg = on ? onAccent(context.accent) : Ink0.text;
    final plate = OnPlate.of(context);
    return Card0(
      onTap: onTap ?? () {},
      instant: true,
      radius: 18,
      pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: on ? context.accent : (plate ? Ink0.raised : Ink0.panel),
      hoverColor: on ? context.accent : (plate ? Ink0.hover : Ink0.raised),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: on ? fg : Ink0.dim), const SizedBox(width: 6)],
          Text(label, style: ts(13.5, w: FontWeight.w500, c: fg)),
          if (note != null) ...[const SizedBox(width: 7), Text(note!, style: ts(12.5, c: on ? fg.withValues(alpha: 0.75) : Ink0.dim))],
        ],
      ),
    );
  }
}

/// Whether [context] is on the page in front. A page can be the top one of its
/// own navigator, like Home inside the app's frame, while a page on an outer
/// navigator covers the whole frame, so every navigator up the tree is checked.
bool onFrontPage(BuildContext context) {
  BuildContext? at = context;
  while (at != null) {
    if (ModalRoute.of(at)?.isCurrent == false) return false;
    at = at.findAncestorStateOfType<NavigatorState>()?.context;
  }
  return true;
}

/// A button. The main one is solid accent (orange); there is at most one on a screen.
class Action0 extends StatelessWidget {
  const Action0(this.label, {super.key, required this.onTap, this.icon, this.main = false, this.start = false, this.focusNode});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool main;

  /// Where a remote's focus begins on this screen.
  final bool start;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = main ? onAccent(context.accent) : Ink0.text;
    return Opacity(
      opacity: off ? 0.4 : 1,
      child: Card0(
        onTap: onTap,
        // Only on the page in front. A page underneath, like Home under a loading
        // page, would otherwise take the remote's focus from the one being shown.
        autofocus: start && isTv && onFrontPage(context),
        focusNode: focusNode,
        radius: 20,
        color: main ? context.accent : Ink0.raised,
        hoverColor: main ? Color.lerp(context.accent, Colors.white, 0.12) : Ink0.hover,
        pad: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 7)],
            Text(label, style: ts(14.5, w: FontWeight.w600, c: fg)),
          ],
        ),
      ),
    );
  }
}

/// A group of rows on one rounded plate, split by hairlines that stop short of
/// the left edge, as in a settings list.
class Group0 extends StatelessWidget {
  const Group0({super.key, required this.children, this.inset = 16});
  final List<Widget> children;
  final double inset;
  @override
  Widget build(BuildContext context) => OnPlate(
    child: Clip0(
      radius: 14,
      child: ColoredBox(
        color: Ink0.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Padding(padding: EdgeInsets.only(left: inset), child: const Divider()),
              children[i],
            ],
          ],
        ),
      ),
    ),
  );
}

/// A source's color, as a small rounded square. Nothing at all until one is chosen.
class SourceDot extends StatelessWidget {
  const SourceDot(this.color, {super.key, this.size = 10});
  final String? color;
  final double size;

  /// The dot for a channel, looked up by [sourceId], with room after it.
  static Widget of(BuildContext context, int? sourceId) {
    final name = sourceId == null ? null : context.storeOnce.sourceMark(sourceId);
    if (name == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(right: 7), child: SourceDot(name, size: 8));
  }

  @override
  Widget build(BuildContext context) {
    final value = sourceMarks[color];
    if (value == null) return const SizedBox.shrink();
    return Container(width: size, height: size, decoration: ShapeDecoration(color: Color(value), shape: squircle(size * 0.3)));
  }
}

class Logo0 extends StatelessWidget {
  const Logo0(this.url, this.name, {super.key, this.size = 42});
  final String? url;
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final letter = Container(
      alignment: Alignment.center,
      color: Ink0.raised,
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: ts(size * 0.42, w: FontWeight.w600, c: Ink0.dim)),
    );
    final u = webArt(url);
    return Clip0(
      radius: size * 0.24,
      child: SizedBox.square(
        dimension: size,
        child: u == null ? letter : NetImage(u, fit: BoxFit.contain, cacheWidth: (size * 2).toInt(), failed: letter),
      ),
    );
  }
}

class Bar0 extends StatelessWidget {
  const Bar0(this.value, {super.key, this.height = 4, this.color});
  final double value;
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: height, color: color ?? Ink0.text, backgroundColor: Ink0.text.withValues(alpha: 0.18)),
  );
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.trailing, this.onTrailing});
  final String title;
  final String? trailing;
  final VoidCallback? onTrailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 12),
    child: Row(
      children: [
        // A long title in a narrow column ends with dots rather than spilling over.
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(22, w: FontWeight.w600))),
        if (trailing != null)
          TextButton(onPressed: onTrailing, child: Text(trailing!, style: ts(14, c: context.accent))),
      ],
    ),
  );
}

class Blank extends StatelessWidget {
  const Blank(this.title, this.body, {super.key, this.action});
  final String title;
  final String body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, textAlign: TextAlign.center, style: ts(22, w: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: ts(15, c: Ink0.dim).copyWith(height: 1.4)),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}

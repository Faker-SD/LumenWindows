import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/device.dart';
import '../core/data/watch_look_data.dart';
import 'look.dart';
import 'strip_drag.dart' show mouseDragSlop;

/// The look of Movies & Shows, which follows Nuvio's layout (the owner's call,
/// 2026-11-04). Numbers come from docs/movies/nuvio-*-reference.md. Nothing in
/// here is copied from Nuvio's code, art or icons.
abstract final class W0 {
  static const bg = Color(0xFF0D0D0D);
  static const raised = Color(0xFF1A1A1A);
  static const card = Color(0xFF242424);
  static const surface = Color(0xFF1E1E1E);
  static const variant = Color(0xFF2D2D2D);
  static const text = Color(0xFFFFFFFF);
  static const text2 = Color(0xFFB3B3B3);
  static const text3 = Color(0xFF808080);
  static const line = Color(0xFF333333);
  static const accent = Color(0xFFF5F5F5);
  static const onAccent = Color(0xFF111111);
  static const rating = Color(0xFFFFD700);
  static const hover = Color(0x14FFFFFF);
  static const glass = Color(0x8C141414);

  static const posterR = 12.0;
  static const cardR = 16.0;
  static const panelR = 20.0;

  static const focus = Duration(milliseconds: 180);
  static const hero = Duration(milliseconds: 450);
  static const enter = Duration(milliseconds: 300);
  static const curve = Cubic(0.2, 0, 0, 1);

  /// Page margin: wider on a TV, where the edges can be cut off.
  // a PC's narrower: Lumen's bar at the left already keeps the page off the edge (the owner, 2026-12-21)
  static double side(BuildContext c) => isTv ? 64 : 32;

  /// A PC page's top margin. The left panel holds the keys, so nothing sits above
  /// the page but the window's own keys.
  static const top = 32.0;
}

/// Plain text in this look's sizes.
TextStyle wt(double size, {FontWeight w = FontWeight.w400, Color c = W0.text, double? height, double spacing = 0}) =>
    ts(size, w: w, c: c).copyWith(height: height, letterSpacing: spacing);

/// Anything pressable in Movies & Shows: hover lifts it on a PC, focus rings it
/// white on a TV. [builder] hears whether it is lit.
class WFocus extends StatefulWidget {
  const WFocus({super.key, required this.builder, this.onTap, this.focusNode, this.autofocus = false, this.onFocus, this.onHover, this.radius = W0.posterR, this.ring = true, this.grow = 1.0, this.tooltip});
  final Widget Function(BuildContext context, bool lit) builder;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocus;
  final ValueChanged<bool>? onHover;
  final double radius;

  /// A white ring while focused.
  final bool ring;

  /// How much it grows while lit.
  final double grow;
  final String? tooltip;
  @override
  State<WFocus> createState() => _WFocusState();
}

class _WFocusState extends State<WFocus> {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  Offset _from = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final lit = _focus || _hover;
    final live = widget.onTap != null;
    Widget out = FocusableActionDetector(
      enabled: live,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: live ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (v) {
        setState(() => _hover = v);
        widget.onHover?.call(v);
      },
      onFocusChange: (v) {
        if (isTv) setState(() => _focus = v);
        widget.onFocus?.call(v);
      },
      onShowFocusHighlight: isTv ? null : (v) => setState(() => _focus = v),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
      child: Listener(
        onPointerDown: (e) {
          _from = e.position;
          if (live && e.buttons == kPrimaryButton) setState(() => _down = true);
        },
        // A press that turns into dragging its row lets the card go back up.
        onPointerMove: (e) {
          if (_down && (e.position - _from).distance > mouseDragSlop) setState(() => _down = false);
        },
        onPointerUp: (_) => mounted ? setState(() => _down = false) : null,
        onPointerCancel: (_) => mounted ? setState(() => _down = false) : null,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.98 : (lit && live ? widget.grow : 1),
            // a poster rises gently and comes down a little quicker (the owner, 2026-12-26)
            duration: motion(context, widget.grow > 1 && lit && !_down ? W0.enter : W0.focus),
            curve: W0.curve,
            child: Container(
              foregroundDecoration: widget.ring && _focus && live
                  ? BoxDecoration(borderRadius: BorderRadius.circular(widget.radius), border: Border.all(color: W0.text, width: 2, strokeAlign: BorderSide.strokeAlignOutside))
                  : null,
              child: widget.builder(context, lit),
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip != null && !isTv) out = Tooltip(message: widget.tooltip, child: out);
    return out;
  }
}

/// The white pill with dark words: Play, Resume, View details.
class WPlayPill extends StatelessWidget {
  const WPlayPill(this.label, {super.key, this.icon = Icons.play_arrow_rounded, this.onTap, this.focusNode, this.autofocus = false, this.big = false, this.textSize});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool big;

  /// The label's size, when a page wants it other than 16, or 17 when [big].
  final double? textSize;
  @override
  Widget build(BuildContext context) {
    final accent = context.store.watchLook.accent;
    return WFocus(
    onTap: onTap,
    focusNode: focusNode,
    autofocus: autofocus,
    radius: 999,
    grow: 1.03,
    builder: (_, lit) => AnimatedContainer(
      duration: motion(context, W0.focus),
      padding: EdgeInsets.symmetric(horizontal: big ? 36 : 28, vertical: big ? 15 : 13),
      // The profile's own accent, from Settings, Look.
      decoration: BoxDecoration(color: lit ? Color.lerp(accent.color, W0.text, 0.18) : accent.color, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: textSize == null ? 22 : textSize! * 1.4, color: accent.onColor), const SizedBox(width: 8)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(textSize ?? (big ? 17 : 16), w: FontWeight.w700, c: accent.onColor))),
        ],
      ),
    ),
    );
  }
}

/// A quiet pill: More info, Add an addon, filters.
class WPill extends StatelessWidget {
  const WPill(this.label, {super.key, this.icon, this.onTap, this.on = false, this.focusNode, this.autofocus = false});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool on;
  final FocusNode? focusNode;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => WFocus(
    onTap: onTap,
    focusNode: focusNode,
    autofocus: autofocus,
    radius: 999,
    grow: 1.03,
    builder: (_, lit) => AnimatedContainer(
      duration: motion(context, W0.focus),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(color: on ? W0.accent : (lit ? const Color(0x33FFFFFF) : const Color(0x1FFFFFFF)), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 19, color: on ? W0.onAccent : W0.text), const SizedBox(width: 8)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600, c: on ? W0.onAccent : W0.text))),
        ],
      ),
    ),
  );
}

/// A round key beside Play: trailer, watched, library, back.
class WRound extends StatelessWidget {
  const WRound(this.icon, {super.key, required this.tip, this.onTap, this.size = 52, this.focusNode});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final double size;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => Semantics(
    label: tip,
    button: true,
    child: WFocus(
      onTap: onTap,
      focusNode: focusNode,
      radius: size,
      grow: 1.06,
      tooltip: tip,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: lit && isTv ? W0.accent : (lit ? const Color(0x33FFFFFF) : const Color(0x1FFFFFFF))),
        child: Icon(icon, size: size * 0.42, color: lit && isTv ? W0.onAccent : W0.text),
      ),
    ),
  );
}

/// A picture placeholder: a soft letter while a poster loads or when it has none.
class WArtGap extends StatelessWidget {
  const WArtGap(this.name, {super.key, this.big = false});
  final String name;
  final bool big;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [W0.variant, W0.raised])),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Text(name.toUpperCase(), maxLines: 3, overflow: TextOverflow.ellipsis, style: wt(big ? 30 : 16, w: FontWeight.w800, c: W0.text2, height: 1.05)),
      ),
    ),
  );
}

/// This profile's Movies & Shows look, from Settings, Look.
WatchLook wlook(BuildContext c) => c.store.watchLook;

/// For an AnimatedSwitcher holding a picture that must cover its box. Its own
/// layout centres the child loosely, which shrinks a picture to its file's size.
Widget wCover(Widget? now, List<Widget> old) => Stack(fit: StackFit.expand, children: [...old, ?now]);

/// What marks progress in Movies & Shows: the player's timeline and its dot,
/// and how far into an episode or film someone got. The profile's own accent
/// from Settings, Look, or, while that is left on White, Vesper's own color
/// from Appearance, so progress never reads as plain white.
Color progressTint(BuildContext c) {
  final a = c.dependOnInheritedWidgetOfExactType<StoreScope>()?.notifier?.watchLook.accent;
  return a == null || a == WAccent.white ? c.accent : a.color;
}

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/data/watch_look_data.dart';
import '../../ui/logo.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import '../profiles.dart';
import 'watch_app_tile.dart';

/// The soft fill on the place you are on, in the profile's accent. White, the
/// default, gives a white-ish fill.
Color watchPickFill(WAccent a, {bool lit = false}) =>
    a == WAccent.white ? Color.fromRGBO(245, 245, 245, lit ? 0.2 : 0.13) : a.color.withValues(alpha: lit ? 0.32 : 0.24);

/// The icon on the place you are on: the accent lifted toward white, so it reads on the fill.
Color watchPickInk(WAccent a) => a == WAccent.white ? W0.text : Color.lerp(a.color, W0.text, 0.45)!;

/// The panel's dark glass: a sheet over the page's own dark at rest, nearly solid
/// once it opens over the page. No live blur, since what is under it is still.
const _rest = Color(0xB3161616);
const _open = Color(0xF7151515);

/// The left panel on a PC: icons only, widening with words on hover or keyboard
/// focus. It slides over the page, which keeps [narrow] as its left margin.
class WatchPanel extends StatefulWidget {
  const WatchPanel({super.key, required this.places, required this.here, required this.onGo, required this.onLeave});

  /// Path, label, icon and picked icon, as in `watchPlaces`.
  final List<(String, String, IconData, IconData)> places;
  final String here;
  final ValueChanged<String> onGo;
  final VoidCallback onLeave;

  static const narrow = 76.0;
  static const wide = 220.0;
  static const _time = Duration(milliseconds: 200);

  @override
  State<WatchPanel> createState() => _WatchPanelState();
}

class _WatchPanelState extends State<WatchPanel> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: WatchPanel._time);
  late final _t = CurvedAnimation(parent: _c, curve: W0.curve, reverseCurve: Curves.easeInCubic);
  bool _hover = false, _focus = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.duration = motion(context, WatchPanel._time);
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  void _set({bool? hover, bool? focus}) {
    _hover = hover ?? _hover;
    _focus = focus ?? _focus;
    _hover || _focus ? _c.forward() : _c.reverse();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _set(hover: true),
    onExit: (_) => _set(hover: false),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) => _set(focus: v),
      child: AnimatedBuilder(animation: _t, builder: (context, _) => _panel(context, _t.value)),
    ),
  );

  Widget _panel(BuildContext context, double v) {
    final w = lerpDouble(WatchPanel.narrow, WatchPanel.wide, v)!;
    // Words fade in once there is room for them, and are gone at rest.
    final words = Curves.easeOut.transform(((v - 0.3) / 0.7).clamp(0.0, 1.0));
    final accent = wlook(context).accent;
    return Container(
      key: const ValueKey('watch panel'),
      width: w,
      decoration: BoxDecoration(
        color: Color.lerp(_rest, _open, v),
        boxShadow: v > 0 ? [BoxShadow(color: Colors.black.withValues(alpha: 0.5 * v), blurRadius: 48, offset: const Offset(12, 0))] : null,
      ),
      // The edge is painted over, so it takes no room from the icons.
      foregroundDecoration: const BoxDecoration(border: Border(right: BorderSide(color: Color(0x12FFFFFF)))),
      child: ClipRect(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The top drags the window, as the rest of the top edge does.
            DragToMoveArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 22, 12, 26),
                // A click on the name goes back to Vesper, as Back to Vesper does (2026-11-09).
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onLeave,
                    child: Tooltip(
                      message: 'Back to Vesper',
                      child: Row(
                        children: [
                          const SizedBox(width: 52, height: 44, child: Center(child: WatchAppIcon(size: 40))),
                          if (v > 0) _words('Movies & Shows', words, wt(16, w: FontWeight.w700, spacing: -0.2)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            for (final p in widget.places)
              _Item(
                key: ValueKey('watch panel tab ${p.$1}'),
                label: p.$2,
                icon: Icon(p.$1 == widget.here ? p.$4 : p.$3, size: 22, color: p.$1 == widget.here ? watchPickInk(accent) : W0.text2),
                on: p.$1 == widget.here,
                accent: accent,
                words: v > 0 ? words : null,
                onTap: () => widget.onGo(p.$1),
              ),
            const Spacer(),
            // The full button once there is room for the name, the avatar alone
            // before. Either way the avatar sits on the icons' line.
            if (v >= 0.5)
              const SizedBox(width: WatchPanel.wide, child: Padding(padding: EdgeInsets.only(left: 7), child: ProfileButton()))
            else
              const SizedBox(width: WatchPanel.narrow, child: ProfileButton(compact: true)),
            _Item(
              key: const ValueKey('watch panel back'),
              label: 'Back to Vesper',
              icon: const VesperLogo(height: 26, words: false),
              on: false,
              accent: accent,
              words: v > 0 ? words : null,
              onTap: widget.onLeave,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

Widget _words(String text, double fade, TextStyle style) => Expanded(
  child: Opacity(
    opacity: fade,
    child: Padding(
      padding: const EdgeInsets.only(left: 1),
      child: Text(text, maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: style),
    ),
  ),
);

/// One place on the panel. The fill grows with the panel, so at rest it is a
/// rounded square around the icon.
class _Item extends StatelessWidget {
  const _Item({super.key, required this.label, required this.icon, required this.on, required this.accent, required this.words, required this.onTap});
  final String label;
  final Widget icon;
  final bool on;
  final WAccent accent;

  /// How far the words have faded in, or null at rest.
  final double? words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    selected: on,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: WFocus(
        onTap: onTap,
        radius: 14,
        builder: (_, lit) => AnimatedContainer(
          duration: motion(context, W0.focus),
          curve: W0.curve,
          height: 48,
          decoration: BoxDecoration(
            color: on ? watchPickFill(accent, lit: lit) : (lit ? const Color(0x1AFFFFFF) : const Color(0x00FFFFFF)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox(width: 52, child: Center(child: icon)),
              if (words != null) _words(label, words!, wt(15, w: FontWeight.w600, c: on || lit ? W0.text : W0.text2)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// One key on the TV rail, in the panel's look. Focus fills it white, the place
/// you are on keeps the soft accent fill.
class WatchRailKey extends StatefulWidget {
  const WatchRailKey({super.key, required this.node, required this.icon, required this.label, required this.on, required this.onTap});
  final FocusNode node;
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  State<WatchRailKey> createState() => _WatchRailKeyState();
}

class _WatchRailKeyState extends State<WatchRailKey> {
  bool _focus = false;
  @override
  Widget build(BuildContext context) {
    final accent = wlook(context).accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: widget.label,
        button: true,
        selected: widget.on,
        child: Column(
          children: [
            WFocus(
              focusNode: widget.node,
              onTap: widget.onTap,
              onFocus: (v) => setState(() => _focus = v),
              ring: false,
              radius: 16,
              grow: 1.1,
              builder: (_, _) => AnimatedContainer(
                duration: motion(context, W0.focus),
                width: 60,
                height: 50,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: _focus ? W0.accent : (widget.on ? watchPickFill(accent) : const Color(0x00FFFFFF))),
                child: Icon(widget.icon, size: 24, color: _focus ? W0.onAccent : (widget.on ? watchPickInk(accent) : W0.text2)),
              ),
            ),
            const SizedBox(height: 5),
            Text(widget.label, style: wt(11, w: FontWeight.w600, c: _focus || widget.on ? W0.text : W0.text3)),
          ],
        ),
      ),
    );
  }
}

/// The TV rail's own sheet, the same glass as the panel at rest.
const watchRailGlass = BoxDecoration(color: _rest, border: Border(right: BorderSide(color: Color(0x12FFFFFF))));

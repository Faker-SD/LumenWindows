import 'dart:async';

import 'package:flutter/material.dart';

import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show tell;

// The whole app restyles on a change, so dragging commits a few times a second.
const _commitEvery = Duration(milliseconds: 90);
const _rainbow = [Color(0xFFFF3B30), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF00C7BE), Color(0xFF0A84FF), Color(0xFFBF5AF2), Color(0xFFFF3B30)];

/// Colors the user made and kept, as `#RRGGBB` codes split by spaces, oldest first.
const savedAccentsPref = 'accent.saved';

/// Enough for a palette, few enough to stay one row on most screens.
const mostSavedAccents = 12;

/// The saved colors in [raw], each once, anything unreadable dropped.
List<String> savedAccents(String? raw) => {
  for (final h in (raw ?? '').split(' '))
    if (parseHex(h) case final c?) hexOf(c),
}.toList();

/// Picks the accent: one of a few presets, a saved color, or any color at all.
class AccentPicker extends StatefulWidget {
  const AccentPicker({super.key});
  @override
  State<AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends State<AccentPicker> {
  final _hex = TextEditingController();
  late HSVColor _hsv;
  late bool _custom;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    final s = context.storeOnce;
    final pref = s.pref('accent');
    _custom = pref != null && pref.startsWith('#') && !savedAccents(s.pref(savedAccentsPref)).contains(pref.toUpperCase());
    _hsv = HSVColor.fromColor(accentFrom(pref));
    _hex.text = hexOf(_hsv.toColor());
  }

  @override
  void dispose() {
    _wait?.cancel();
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor c, {bool typed = false}) {
    setState(() {
      _hsv = c;
      if (!typed) _hex.text = hexOf(c.toColor());
    });
    if (_wait?.isActive ?? false) return;
    final store = context.storeOnce;
    _wait = Timer(_commitEvery, () => store.setPref('accent', hexOf(_hsv.toColor())));
  }

  void _typed(String text) {
    final c = parseHex(text);
    if (c != null) _set(HSVColor.fromColor(c), typed: true);
  }

  void _preset(String name) {
    final s = context.storeOnce;
    setState(() {
      _custom = false;
      _hsv = HSVColor.fromColor(Color(accents[name]!));
      _hex.text = hexOf(_hsv.toColor());
    });
    s.setPref('accent', name);
  }

  void _use(String hex) {
    _wait?.cancel();
    setState(() {
      _custom = false;
      _hsv = HSVColor.fromColor(parseHex(hex)!);
      _hex.text = hex;
    });
    context.storeOnce.setPref('accent', hex);
  }

  /// Keeps the color being made as a dot of its own, and picks it.
  void _save() {
    final s = context.storeOnce;
    final hex = hexOf(_hsv.toColor());
    final saved = savedAccents(s.pref(savedAccentsPref));
    if (saved.contains(hex)) return;
    if (saved.length >= mostSavedAccents) {
      tell(context, '$mostSavedAccents colors are saved, the most there can be. Hold one to remove it, then save this one.');
      return;
    }
    s.setPref(savedAccentsPref, [...saved, hex].join(' '));
    _use(hex);
  }

  Future<void> _hold(BuildContext dot, String hex) async {
    final s = context.storeOnce;
    final pick = await showMenuBelow<bool>(dot, [const PopupMenuItem(value: true, child: Text('Remove from saved'))]);
    if (pick != true || !mounted) return;
    s.setPref(savedAccentsPref, [for (final h in savedAccents(s.pref(savedAccentsPref))) if (h != hex) h].join(' '));
  }

  Widget _dot(Color? c, {required bool on, required String tip, required VoidCallback onTap, VoidCallback? onHold}) => Tooltip(
    message: tip,
    child: Press0(
      onTap: onTap,
      radius: 17,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onHold,
        onSecondaryTap: onHold,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: quick,
            curve: ease,
            width: 34,
            height: 34,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? Ink0.text : Colors.transparent, width: 2)),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: c, gradient: c == null ? const SweepGradient(colors: _rainbow) : null),
              child: on ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final current = s.pref('accent') ?? defaultAccent;
    final saved = savedAccents(s.pref(savedAccentsPref));
    final shown = _hsv.toColor();
    final isSaved = saved.contains(hexOf(shown));
    // A color made earlier and since removed from saved still shows on the rainbow.
    final loose = current.startsWith('#') && !saved.contains(current.toUpperCase());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final e in accents.entries) _dot(Color(e.value), on: !_custom && current == e.key, tip: e.key, onTap: () => _preset(e.key)),
            for (final hex in saved)
              Builder(
                builder: (dot) => TvMenu(
                  onMenu: () => _hold(dot, hex),
                  child: _dot(accentFrom(hex), on: !_custom && current.toUpperCase() == hex, tip: '$hex, saved', onTap: () => _use(hex), onHold: () => _hold(dot, hex)),
                ),
              ),
            _dot(null, on: _custom || loose, tip: 'Any color', onTap: () {
              setState(() => _custom = true);
              _set(_hsv);
            }),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: ease,
          alignment: Alignment.topCenter,
          child: !_custom
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Track('Color', _hsv.hue / 360, _rainbow, (v) => _set(_hsv.withHue(v * 359.9))),
                      _Track('Depth', _hsv.saturation, [_hsv.withSaturation(0).toColor(), _hsv.withSaturation(1).toColor()], (v) => _set(_hsv.withSaturation(v))),
                      _Track('Brightness', (_hsv.value - minAccentValue) / (1 - minAccentValue), [_hsv.withValue(minAccentValue).toColor(), _hsv.withValue(1).toColor()], (v) => _set(_hsv.withValue(minAccentValue + v * (1 - minAccentValue)))),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(width: 34, height: 34, decoration: ShapeDecoration(color: shown, shape: squircle(9))),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 120,
                            child: TvField(child: TextField(controller: _hex, onChanged: _typed, style: ts(14), decoration: const InputDecoration(isDense: true, hintText: '#0A84FF', fillColor: Ink0.raised))),
                          ),
                          const SizedBox(width: 10),
                          Action0(isSaved ? 'Saved' : 'Save color', icon: isSaved ? Icons.check_rounded : Icons.bookmark_add_outlined, onTap: isSaved ? null : _save),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// A slider drawn as its own color range.
class _Track extends StatelessWidget {
  const _Track(this.label, this.value, this.colors, this.onChanged);
  final String label;
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  static const _h = 22.0;

  /// One press of Left or Right on a remote.
  static const _step = 0.02;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        SizedBox(width: 84, child: Text(label, style: ts(13.5, c: Ink0.dim))),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) {
              void at(Offset p) => onChanged((p.dx / box.maxWidth).clamp(0.0, 1.0));
              void step(double by) => onChanged((value + by).clamp(0.0, 1.0));
              return Press0(
                onTap: null,
                onLeft: () => step(-_step),
                onRight: () => step(_step),
                radius: _h / 2,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => at(d.localPosition),
                  onHorizontalDragUpdate: (d) => at(d.localPosition),
                  child: SizedBox(
                    height: _h,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(height: 10, decoration: ShapeDecoration(gradient: LinearGradient(colors: colors), shape: const StadiumBorder())),
                        Positioned(
                          left: value.clamp(0.0, 1.0) * box.maxWidth - _h / 2,
                          child: Container(
                            width: _h,
                            height: _h,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [BoxShadow(color: Ink0.bg.withValues(alpha: 0.5), blurRadius: 6, offset: const Offset(0, 1))]),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 11),
      ],
    ),
  );
}

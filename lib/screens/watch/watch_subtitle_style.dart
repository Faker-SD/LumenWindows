import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/data/player_prefs.dart';
import '../../core/data/subtitle_data.dart';
import '../../core/device.dart';
import '../../ui/look.dart';
import '../../ui/subtitle_look.dart';
import '../../ui/watch_look.dart';

// The Subtitles panel's two tabs: Tracks, the list it always had, and Style,
// how they look. Every Style change shows on the picture behind the panel at
// once, and nothing here touches playback: it keeps playing exactly as it was.

enum _Tab { tracks, style }

/// Tracks and Style, with [tracks] as the first.
class SubtitleTabs extends StatefulWidget {
  const SubtitleTabs({super.key, required this.tracks, this.anime = false});
  final Widget tracks;

  /// What plays is anime.
  final bool anime;
  @override
  State<SubtitleTabs> createState() => _SubtitleTabsState();
}

class _SubtitleTabsState extends State<SubtitleTabs> {
  _Tab _tab = _Tab.tracks;

  void _pick(_Tab t) {
    setState(() => _tab = t);
    subtitleLive.styling = t == _Tab.style;
  }

  @override
  void dispose() {
    // The picture listens, and may not be told while the panel is coming down.
    if (subtitleLive.styling) WidgetsBinding.instance.addPostFrameCallback((_) => subtitleLive.styling = false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: _Segments(items: const {_Tab.tracks: 'Tracks', _Tab.style: 'Style'}, value: _tab, onPick: _pick),
      ),
      const SizedBox(height: 14),
      Expanded(child: _tab == _Tab.tracks ? widget.tracks : SubtitleStylePane(anime: widget.anime)),
    ],
  );
}

/// A row of choices in one round track, the chosen one lit.
class _Segments<T> extends StatelessWidget {
  const _Segments({required this.items, required this.value, required this.onPick});
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(999)),
    child: Row(
      children: [
        for (final e in items.entries)
          Expanded(
            child: WFocus(
              onTap: () => onPick(e.key),
              radius: 999,
              builder: (_, lit) => AnimatedContainer(
                duration: motion(context, W0.focus),
                padding: const EdgeInsets.symmetric(vertical: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: e.key == value ? W0.accent : (lit ? const Color(0x14FFFFFF) : Colors.transparent), borderRadius: BorderRadius.circular(999)),
                child: Text(e.value, style: wt(15, w: FontWeight.w600, c: e.key == value ? W0.onAccent : W0.text)),
              ),
            ),
          ),
      ],
    ),
  );
}

/// How subtitles look: the same settings as Settings, Playback.
class SubtitleStylePane extends StatelessWidget {
  const SubtitleStylePane({super.key, this.anime = false});

  /// What plays is anime, so the pane says when the Anime font stands in.
  final bool anime;

  static Widget _head(String text, {String? value}) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Row(
      children: [
        Expanded(child: Text(text, style: wt(14, w: FontWeight.w600, c: W0.text2))),
        if (value != null) Text(value, style: wt(14, w: FontWeight.w600)),
      ],
    ),
  );

  static Widget _chips(List<(String, bool, VoidCallback)> items) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final (label, on, tap) in items) WPill(label, on: on, onTap: tap)],
  );

  static Widget _swatches(String kind, Map<String, Color> colors, String picked, ValueChanged<String> onPick) => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [for (final e in colors.entries) _Swatch(key: ValueKey('subtitle-$kind-${e.key}'), name: e.key, color: e.value, on: e.key == picked, onTap: () => onPick(e.key))],
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final st = s.subtitleStyle;
    final size = subtitleSizeName(st.size);
    void set(String pref, String v) => s.setPref(pref, v);
    return ListenableBuilder(
      listenable: subtitleLive,
      builder: (_, _) {
        final at = subtitleLive.position ?? st.position;
        return ListView(
          padding: const EdgeInsets.only(right: 8, bottom: 24),
          children: [
            _head('Font', value: st.font.label),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final f in SubtitleFont.values) SubtitleFontTile(key: ValueKey('subtitle-font-${f.name}'), font: f, on: st.font == f, onTap: () => set(subtitleFontPref, f.name))],
            ),
            _head('Anime uses its own font'),
            _chips([('On', st.animeFont, () => set(subtitleAnimeFontPref, '1')), ('Off', !st.animeFont, () => set(subtitleAnimeFontPref, '0'))]),
            if (anime && st.animeFont && st.font != SubtitleFont.anime)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('This is anime, so it shows in the Anime font. Turn this off to use ${st.font.label} here too.', style: wt(13, c: W0.text3, height: 1.4)),
              ),
            _head('Text color', value: st.color),
            _swatches('color', subtitleColors, st.color, (v) => set(subtitleColorPref, v)),
            _head('Outline color', value: st.outline),
            _swatches('outline', subtitleOutlines, st.outline, (v) => set(subtitleOutlinePref, v)),
            _head('Outline thickness'),
            _chips([for (final e in SubtitleEdge.values) (e.label, st.edge == e, () => set(subtitleEdgePref, e.name))]),
            _head('Background box'),
            _chips([for (final b in subtitleBoxLevels) (b == 0 ? 'Off' : '$b%', st.box == b, () => set(subtitleBoxPref, '$b'))]),
            _head('Size'),
            _chips([for (final e in subtitleSizeNames.entries) (e.key, size == e.key, () => set(subtitleSizePref, '${e.value}'))]),
            _head('Position', value: subtitlePositionName(at)),
            SubtitlePositionSlider(
              value: st.position,
              onLive: (p) => subtitleLive.position = p,
              onDone: (p) {
                set(subtitlePositionPref, '$p');
                subtitleLive.position = null;
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 18),
              child: Text('Changes show on the picture as you make them.', style: wt(13, c: W0.text3, height: 1.4)),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: WPill(
                'Reset to default',
                icon: Icons.restart_alt_rounded,
                onTap: () {
                  subtitleLive.position = null;
                  s.resetSubtitleStyle();
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One font to pick: "Aa" drawn in it, with its name below.
class SubtitleFontTile extends StatelessWidget {
  const SubtitleFontTile({super.key, required this.font, required this.on, required this.onTap});
  final SubtitleFont font;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${font.label} font',
    selected: on,
    button: true,
    child: WFocus(
      onTap: onTap,
      radius: 10,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        width: 92,
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        decoration: BoxDecoration(
          color: on ? const Color(0x1AFFFFFF) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? W0.text : (lit ? const Color(0x99FFFFFF) : const Color(0x33FFFFFF)), width: on ? 2 : 1.5),
        ),
        child: Column(
          children: [
            Text('Aa', style: subtitleFace(font).copyWith(fontSize: 26, height: 1.1, color: W0.text)),
            const SizedBox(height: 4),
            Text(font.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, w: FontWeight.w600, c: on ? W0.text : W0.text2)),
          ],
        ),
      ),
    ),
  );
}

/// One color to pick, round, with its name as the tip.
class _Swatch extends StatelessWidget {
  const _Swatch({super.key, required this.name, required this.color, required this.on, required this.onTap});
  final String name;
  final Color color;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    label: name,
    selected: on,
    button: true,
    child: WFocus(
      onTap: onTap,
      radius: 999,
      grow: 1.08,
      tooltip: name,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: on ? W0.text : (lit ? const Color(0x99FFFFFF) : const Color(0x33FFFFFF)), width: on ? 3 : 1.5),
        ),
        child: on ? Icon(Icons.check_rounded, size: 20, color: color.computeLuminance() > 0.4 ? W0.onAccent : W0.text) : null,
      ),
    ),
  );
}

/// Moves subtitles up and down the picture. While it moves, [onLive] hears
/// every step so the picture follows; [onDone] hears once, when the drag ends
/// or a remote's presses stop, so the setting is saved once.
class SubtitlePositionSlider extends StatefulWidget {
  const SubtitlePositionSlider({super.key, required this.value, required this.onLive, required this.onDone});
  final int value;
  final ValueChanged<int> onLive;
  final ValueChanged<int> onDone;
  @override
  State<SubtitlePositionSlider> createState() => _SubtitlePositionSliderState();
}

/// Presses this close together save once, after the last.
const subtitleStepSave = Duration(milliseconds: 600);

class _SubtitlePositionSliderState extends State<SubtitlePositionSlider> {
  final _node = FocusNode(debugLabel: 'subtitle position');
  int? _live;
  Timer? _save;
  bool _focused = false;
  static const _thumb = 22.0;

  int get _now => _live ?? widget.value;
  static const _span = subtitlePositionMost - subtitlePositionLeast;

  void _move(int p) {
    final to = p.clamp(subtitlePositionLeast, subtitlePositionMost);
    if (to == _now && _live != null) return;
    setState(() => _live = to);
    widget.onLive(to);
  }

  // Left is the bottom edge, right is as high as they go.
  void _at(double dx, double width) {
    final f = ((dx - _thumb / 2) / (width - _thumb)).clamp(0.0, 1.0);
    _move((subtitlePositionMost - f * _span).round());
  }

  void _done() {
    _save?.cancel();
    _save = null;
    final p = _live;
    if (p == null) return;
    widget.onDone(p);
    setState(() => _live = null);
  }

  void _step(int by) {
    _move(_now + by);
    _save?.cancel();
    _save = Timer(subtitleStepSave, _done);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Higher on the picture is a smaller number.
    final up = k == LogicalKeyboardKey.arrowRight || (!isTv && k == LogicalKeyboardKey.arrowUp);
    final down = k == LogicalKeyboardKey.arrowLeft || (!isTv && k == LogicalKeyboardKey.arrowDown);
    if (!up && !down) return KeyEventResult.ignored;
    _step(up ? -subtitlePositionStep : subtitlePositionStep);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _save?.cancel();
    final p = _live;
    final done = widget.onDone;
    // Saving tells the screens, which may not hear it while this comes down.
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => done(p));
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = (subtitlePositionMost - _now) / _span;
    return Semantics(
      label: 'Subtitle position',
      value: subtitlePositionName(_now),
      slider: true,
      child: Focus(
        focusNode: _node,
        onKeyEvent: _key,
        onFocusChange: (v) {
          setState(() => _focused = v);
          if (!v && _save != null) _done();
        },
        child: Row(
          children: [
            Text('Bottom', style: wt(13, c: W0.text3)),
            const SizedBox(width: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) {
                  final w = box.maxWidth;
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const ValueKey('subtitle-position'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (d) {
                        _node.requestFocus();
                        _at(d.localPosition.dx, w);
                      },
                      onHorizontalDragUpdate: (d) => _at(d.localPosition.dx, w),
                      onHorizontalDragEnd: (_) => _done(),
                      onHorizontalDragCancel: _done,
                      onTapUp: (d) {
                        _node.requestFocus();
                        _at(d.localPosition.dx, w);
                        _done();
                      },
                      child: SizedBox(
                        height: 44,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Positioned(
                              left: _thumb / 2,
                              right: _thumb / 2,
                              child: Container(height: 6, decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(3))),
                            ),
                            Positioned(
                              left: _thumb / 2,
                              width: (w - _thumb) * f,
                              child: Container(height: 6, decoration: BoxDecoration(color: W0.accent, borderRadius: BorderRadius.circular(3))),
                            ),
                            Positioned(
                              left: (w - _thumb) * f,
                              child: Container(
                                width: _thumb,
                                height: _thumb,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: W0.text,
                                  border: _focused ? Border.all(color: W0.text, width: 2, strokeAlign: BorderSide.strokeAlignOutside) : null,
                                  boxShadow: _focused ? const [BoxShadow(color: Color(0x66FFFFFF), blurRadius: 8)] : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Text('Higher', style: wt(13, c: W0.text3)),
          ],
        ),
      ),
    );
  }
}

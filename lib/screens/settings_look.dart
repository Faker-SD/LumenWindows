import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/home_data.dart';
import '../core/data/look_data.dart';
import '../core/data/title_data.dart';
import '../core/store.dart';
import '../core/sync/lumen_sync.dart' show LumenSync, lumenMirrorPref;
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'color_picker.dart';
import 'guide.dart' show guideSizes;
import 'guide_grid.dart' show GuideStyle;
import 'home.dart' show showCustomizeHome;
import 'nav.dart';
import 'settings_box.dart';
import 'source_page.dart' show SettingLine, tell;

/// A small heading between runs of settings on one page.
class SettingHead extends StatelessWidget {
  const SettingHead(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(title, style: ts(15, w: FontWeight.w600, c: Ink0.dim)),
  );
}

/// Applies the size when the slider is let go. Rescaling during a drag would
/// move the slider out from under the pointer.
class _SizeLine extends StatefulWidget {
  const _SizeLine(this.value, this.onDone);
  final double value;
  final ValueChanged<double> onDone;
  @override
  State<_SizeLine> createState() => _SizeLineState();
}

class _SizeLineState extends State<_SizeLine> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final k = _drag ?? widget.value;
    return SettingLine(
      'Interface size',
      note: 'Makes everything larger or smaller. Ctrl + and Ctrl - do the same, as does Ctrl and the mouse wheel. A small window holds it back so nothing is cut off.',
      trailing: Text('${(k * 100).round()}%', style: ts(14.5).copyWith(fontFeatures: tabular)),
      below: Slider(
        value: k,
        min: scaleLeast,
        max: scaleMost,
        divisions: ((scaleMost - scaleLeast) / scaleStep).round(),
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          setState(() => _drag = null);
          widget.onDone(v);
        },
      ),
    );
  }
}

class InterfaceSection extends StatelessWidget {
  const InterfaceSection({super.key});

  Widget _sort(Store s, String title, String kind) {
    final on = s.mediaSort(kind);
    return SettingLine(
      title,
      below: Wrap(spacing: 6, runSpacing: 6, children: [for (final e in mediaSorts.entries) Tag(e.value, on: e.key == on, onTap: () => s.setPref('${kind}_sort', e.key))]),
    );
  }

  Widget _flip(Store s, String pref, String label, bool on) => Tag(label, on: on, onTap: () => s.setPref(pref, on ? '0' : '1'));

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final look = GuideStyle(s);
    final k = s.uiScale;
    final size = guideSizes.containsKey(s.pref('guide.size')) ? s.pref('guide.size')! : 'Standard';
    final group = Group0(
      children: [
        // A TV already draws everything to fit the set.
        if (!isTv)
          _SizeLine(k, s.setUiScale),
        SettingLine(
          'Density',
          note: 'How much room rows get. Live, Movies and Series follow it.',
          below: Strip0(wheel: false, child: Picker0<Density>(items: {for (final d in Density.values) d: d.label}, value: s.density, onPick: (d) => s.setPref(densityPref, d.name))),
        ),
        SettingLine(
          'Open Lumen on',
          note: 'The screen you land on at launch. Last screen picks up where you left off.',
          below: Strip0(wheel: false, child: Picker0<String>(items: openOnChoices, value: s.openOn, onPick: (v) => s.setPref(openOnPref, v))),
        ),
        SettingLine('Clock', note: 'How times read everywhere in Lumen.', trailing: Picker0<bool>(items: const {false: '3:05 PM', true: '15:05'}, value: s.clock24, onPick: (v) => s.setPref(clockPref, v ? '24' : '12'))),
        SettingLine('Guide layout', note: 'Grid shows the schedule across time. List shows one row per channel with what is on now and next.', trailing: Picker0<bool>(items: const {false: 'Grid', true: 'List'}, value: s.pref('guide.view') == 'list', onPick: (v) => s.setPref('guide.view', v ? 'list' : 'grid'))),
        SettingLine('Guide rows', note: 'How tall each channel is in the grid.', trailing: Picker0<String>(items: {for (final n in guideSizes.keys) n: n}, value: size, onPick: (v) => s.setPref('guide.size', v))),
        SettingLine(
          'Guide style',
          note: 'What each row and programme shows.',
          below: Wrap(spacing: 6, runSpacing: 6, children: [_flip(s, 'guide.numbers', 'Channel numbers', look.numbers), _flip(s, 'guide.logos', 'Channel logos', look.logos), _flip(s, 'guide.left', 'Time left', look.timeLeft), _flip(s, 'guide.sports', 'Mark sports', look.sports)]),
        ),
        _sort(s, 'Movies sort order', 'movie'),
        _sort(s, 'Series sort order', 'series'),
        SettingLine(
          'Home sections',
          note: 'Choose which rows Home shows, and in what order.',
          trailing: Wrap(
            spacing: 8,
            children: [
              Action0('Customize', onTap: () => showCustomizeHome(context)),
              Action0('Reset', onTap: () {
                s.resetHomeLayout();
                tell(context, 'Home is back to its starting layout.');
              }),
            ],
          ),
        ),
        SettingLine('Clean up channel names', note: 'Takes country prefixes and tags like VIP off channel names. Turn it off to see them as your provider sent them.', trailing: Switch(value: s.pref(cleanNamesPref) != '0', onChanged: (v) => s.setPref(cleanNamesPref, v ? '1' : '0'))),
        SettingLine('Group channel copies', note: 'Shows the UHD, FHD, HD and SD copies of a channel as one row, on the best copy. The player can still reach the others.', trailing: Switch(value: s.pref(groupVariantsPref) == '1', onChanged: (v) => s.setPref(groupVariantsPref, v ? '1' : '0'))),
      ],
    );
    if (!isTv) return group;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [group, const SettingHead('This box'), const BoxSettings()]);
  }
}

/// A look drawn small, from the colors it really uses.
class _ToneCard extends StatelessWidget {
  const _ToneCard(this.tone, {required this.on, required this.onTap});
  final Tone tone;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, Color c, {double h = 4}) => Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)));
    final glow = context.accent.withValues(alpha: 0.34 * tone.glow);
    return SizedBox(
      width: 176,
      child: Card0(
        onTap: onTap,
        color: on ? Ink0.hover : Ink0.panel,
        pad: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Clip0(
              radius: 9,
              child: Container(
                height: 96,
                decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(-1, -1), radius: 1.4, colors: [Color.alphaBlend(glow, tone.bg), tone.bg])),
                padding: const EdgeInsets.all(9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(16, context.accent), const SizedBox(height: 6), bar(22, Ink0.dim), const SizedBox(height: 6), bar(18, Ink0.faint), const SizedBox(height: 6), bar(20, Ink0.faint)]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(height: 30, decoration: BoxDecoration(color: tone.glass, borderRadius: BorderRadius.circular(5), border: Border.all(color: Ink0.line))),
                          const SizedBox(height: 7),
                          Container(height: 26, padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: tone.solid, borderRadius: BorderRadius.circular(5)), child: Row(children: [bar(36, Ink0.text), const Spacer(), bar(12, context.accent, h: 6)])),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(child: Text(tone.name, overflow: TextOverflow.ellipsis, style: ts(14, w: on ? FontWeight.w600 : FontWeight.w400))),
                if (on) Icon(Icons.check_rounded, size: 16, color: context.accent),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AppearanceSection extends StatelessWidget {
  const AppearanceSection({super.key});

  Widget _menu(Store s) {
    final hidden = s.menuHidden;
    // Movies and Series come and go with their own setting above.
    final groups = arrangeNav(menuNav, (n) => n.$1, hidden: s.showProviderVod ? const {} : providerVodPaths, order: s.menuOrder);
    return Group0(
      children: [
        for (final (_, items) in groups)
          for (final (i, n) in items.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Icon(n.$3, size: 18, color: Ink0.dim),
                  const SizedBox(width: 12),
                  Expanded(child: Text(n.$2, style: ts(15))),
                  IconButton(tooltip: 'Move up', iconSize: 18, visualDensity: VisualDensity.compact, onPressed: i == 0 ? null : () => s.moveMenu([for (final x in items) x.$1], i, -1), icon: const Icon(Icons.keyboard_arrow_up_rounded)),
                  IconButton(tooltip: 'Move down', iconSize: 18, visualDensity: VisualDensity.compact, onPressed: i == items.length - 1 ? null : () => s.moveMenu([for (final x in items) x.$1], i, 1), icon: const Icon(Icons.keyboard_arrow_down_rounded)),
                  const SizedBox(width: 6),
                  Switch(value: !hidden.contains(n.$1), onChanged: (v) => s.setMenuShown(n.$1, v)),
                ],
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final on = s.pref(themePref) ?? defaultTone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Theme', style: ts(15.5, w: FontWeight.w500)),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, children: [for (final e in tones.entries) _ToneCard(e.value, on: e.key == on, onTap: () => s.setPref(themePref, e.key))]),
        const SizedBox(height: 16),
        // the owner, 2026-12-03: whether this PC is arranged and looks as the other devices
        if (!isTv)
          SettingLine(
            'The same on all my devices',
            note: 'On: Movies\' rows, collections, Home\'s order and how posters look are the same as on your phone and TV with this on. Off: this PC keeps its own. Continue watching, My list, add-ons, Live TV, subtitles and profiles are shared either way.',
            trailing: Switch(
              value: s.pref(lumenMirrorPref) != '0',
              onChanged: (v) {
                s.setPref(lumenMirrorPref, v ? '1' : '0');
                if (v) LumenSync.running?.syncNow();
              },
            ),
          ),
        const SettingLine('Accent color', note: 'Used for highlights, links, progress bars and the sidebar. Pick a preset or the rainbow for any color. Save colors you make to keep them here, and hold one to remove it.', below: AccentPicker()),
        if (!isTv)
          SettingLine('Open in full screen', note: 'Lumen covers the whole screen, the taskbar too, as a game does. F, or the key beside Minimize, goes in and out of it.', trailing: Switch(value: s.pref(startFullPref) == '1', onChanged: (v) {
            s.setPref(startFullPref, v ? '1' : '0');
            windowManager.setFullScreen(v);
          })),
        if (!isTv)
          SettingLine(
            'Menu',
            note: 'Side: the menu with its places in groups. Bottom: floating at the foot of the window, as on Lumen for the phone. Left rail: a thin line of icons whose names slide out under the mouse.',
            below: Wrap(spacing: 8, children: [
              for (final (v, name) in const [('0', 'Side'), ('1', 'Bottom'), ('2', 'Left rail')])
                ChoiceChip(label: Text(name), selected: (s.bottomMenu ? '1' : s.railMenu ? '2' : '0') == v, onSelected: (_) => s.setPref(bottomMenuPref, v)),
            ]),
          ),
        if (s.railMenu)
          SettingLine(
            'Left rail',
            note: 'Opens under the mouse: icons only until the mouse is on it, then the names slide out. Always names: it stays open. Icons only: it never opens. Right-click a place on the rail to take it off.',
            below: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (v, name) in const [('hover', 'Opens under the mouse'), ('names', 'Always names'), ('icons', 'Icons only')])
                ChoiceChip(label: Text(name), selected: s.railOpen == v, onSelected: (_) => s.setPref(railOpenPref, v)),
            ]),
          ),
        if (!isTv && !s.bottomMenu && !s.railMenu) SettingLine('Menu labels', note: 'Show names beside the icons in the side menu. Off leaves only the icons, and Lumen remembers.', trailing: Switch(value: s.sideLabels, onChanged: (v) => s.setPref(sideLabelsPref, v ? '1' : '0'))),
        const SettingHead('Side menu'),
        SettingLine(
          'Movies and Series',
          note: s.showProviderVod
              ? 'Your TV source\'s own movies and series are in the side menu and on Home. Turn this off to leave films and shows to Movies & Shows.'
              : 'Your TV source\'s own movies and series are hidden, since Movies & Shows plays films and shows. Turn this on to add Movies and Series to the side menu and Home.',
          trailing: Switch(key: const Key('provider-vod'), value: s.showProviderVod, onChanged: (v) => s.setPref(providerVodPref, v ? '1' : '0')),
        ),
        const SizedBox(height: 8),
        _menu(s),
        const SizedBox(height: 10),
        Action0('Reset menu', onTap: () {
          s.resetMenu();
          tell(context, 'The side menu is back to how it started.');
        }),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/addons/stream_trim.dart';
import '../../core/data/watch_look_data.dart';
import '../../core/data/watch_progress_data.dart' show watchKeepFrom, watchKeepFromChoices, watchKeepFromPref;
import '../../core/downloads/downloader.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_addons.dart';
import 'watch_ratings.dart' show MdbListKeyRow;
import 'watch_sub_langs.dart' show arrangeSubLangs;
import 'watch_download_play.dart' show openFolder, pickFolder;

part 'watch_settings_downloads.dart';
part 'watch_settings_play.dart';

/// What Play does: straight to the best ready stream (the default), the same
/// source as last time, or the streams page to pick. Read by watch_go.dart.
const watchAutoplayPref = 'watch.autoplay';
const watchAutoplayChoices = {'first': 'First addon in my list', 'best': 'Best ready stream', 'last': 'Same as last time', 'off': 'Off, I pick'};

/// What clicking a film's poster does: open its page (the default), or play
/// it at once, as Play does (the owner's ask, 2026-11-09). A series always
/// opens its page, where the episode is chosen.
const watchClickPref = 'watch.click';
const watchClickChoices = {'page': 'Open its page', 'play': 'Play it'};

enum WatchSettingsTab { look, playback, sources, subtitles, addons, downloads }

/// Movies & Shows' own settings: how it looks, its addons, and playback.
/// Everything here belongs to the open profile.
class WatchSettings extends StatefulWidget {
  const WatchSettings({super.key, this.tab = WatchSettingsTab.look});
  final WatchSettingsTab tab;
  @override
  State<WatchSettings> createState() => _WatchSettingsState();
}

class _WatchSettingsState extends State<WatchSettings> {
  late var _tab = widget.tab;

  static const _names = {WatchSettingsTab.playback: 'Playing', WatchSettingsTab.sources: 'Sources', WatchSettingsTab.subtitles: 'Subtitles & ratings', WatchSettingsTab.addons: 'Addons', WatchSettingsTab.look: 'Look', WatchSettingsTab.downloads: 'Downloads'};

  @override
  Widget build(BuildContext context) {
    final top = isTv ? tvSafe.top + 8 : W0.top;
    final side = W0.side(context);
    final narrow = MediaQuery.sizeOf(context).width < 900;
    final nav = [for (final t in WatchSettingsTab.values) if (!isTv || t != WatchSettingsTab.downloads) _NavKey(_names[t]!, on: t == _tab, onTap: () => setState(() => _tab = t))];
    final body = switch (_tab) {
      WatchSettingsTab.look => const _Look(),
      WatchSettingsTab.addons => const WatchAddons(inset: EdgeInsets.fromLTRB(0, 0, 0, 48)),
      WatchSettingsTab.playback => const _Playing(),
      WatchSettingsTab.sources => const _Sources(),
      WatchSettingsTab.subtitles => const _SubsRatings(),
      WatchSettingsTab.downloads => const _Downloads(),
    };
    if (narrow) {
      return Padding(
        padding: EdgeInsets.fromLTRB(side, top, side, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TvStart(child: Wrap(spacing: 8, runSpacing: 8, children: nav)),
            const SizedBox(height: 18),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(side, top, side, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 200,
            child: TvStart(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: nav),
            ),
          ),
          const SizedBox(width: 28),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _NavKey extends StatelessWidget {
  const _NavKey(this.label, {required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: WFocus(
      onTap: onTap,
      radius: 12,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: on ? W0.card : (lit ? W0.hover : Colors.transparent), borderRadius: BorderRadius.circular(12)),
        child: Text(
          label,
          style: wt(15, w: FontWeight.w600, c: on ? W0.text : W0.text2),
        ),
      ),
    ),
  );
}

/// One setting: its name and a line about it on the left, the choice on the right.
class _Row extends StatelessWidget {
  const _Row(this.name, {this.about, required this.child});
  final String name;
  final String? about;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(14)),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 10,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: wt(15, w: FontWeight.w600)),
            if (about != null) ...[const SizedBox(height: 3), Text(about!, style: wt(12.5, c: W0.text3))],
          ],
        ),
        child,
      ],
    ),
  );
}

/// A row of small choices, the picked one white.
class _Choices<T> extends StatelessWidget {
  const _Choices({required this.items, required this.value, required this.onPick});
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final e in items.entries)
        Semantics(
          selected: e.key == value,
          child: WFocus(
            onTap: () => onPick(e.key),
            radius: 999,
            builder: (_, lit) => AnimatedContainer(
              duration: motion(context, W0.focus),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(color: e.key == value ? W0.accent : (lit ? const Color(0xFF3A3A3A) : W0.variant), borderRadius: BorderRadius.circular(999)),
              child: Text(
                e.value,
                style: wt(13, w: FontWeight.w600, c: e.key == value ? W0.onAccent : W0.text2),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Switch extends StatelessWidget {
  const _Switch({required this.on, required this.onChanged, required this.label});
  final bool on;
  final ValueChanged<bool> onChanged;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    label: label,
    child: WFocus(
      key: ValueKey('switch $label'),
      onTap: () => onChanged(!on),
      radius: 999,
      builder: (_, _) => AnimatedContainer(
        duration: motion(context, W0.focus),
        width: 46,
        height: 26,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(color: on ? W0.accent : W0.variant, borderRadius: BorderRadius.circular(999)),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(shape: BoxShape.circle, color: on ? W0.onAccent : W0.text3),
        ),
      ),
    ),
  );
}

class _Look extends StatelessWidget {
  const _Look();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final l = s.watchLook;
    void set(WatchLook n) => s.setWatchLook(n);
    final rows = [
      Text('Look', style: wt(28, w: FontWeight.w800, spacing: -0.6)),
      const SizedBox(height: 6),
      Text('Only for Movies & Shows, and only for this profile.', style: wt(14, c: W0.text2)),
      const SizedBox(height: 18),
      _Row(
        'Accent',
        about: 'Play buttons, focus and the app tile',
        child: Wrap(
          spacing: 8,
          children: [
            for (final a in WAccent.values)
              Semantics(
                label: a.label,
                selected: a == l.accent,
                child: WFocus(
                  onTap: () => set(l.copyWith(accent: a)),
                  radius: 999,
                  tooltip: a.label,
                  builder: (_, _) => Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: a.color,
                      border: Border.all(color: a == l.accent ? W0.text : Colors.transparent, width: 2.5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      _Row(
        'Pure black',
        about: 'Best on OLED screens',
        child: _Switch(
          label: 'Pure black',
          on: l.pureBlack,
          onChanged: (v) => set(l.copyWith(pureBlack: v)),
        ),
      ),
      _Row(
        'Home banner',
        about: 'The big title at the top of Home',
        child: _Choices<WBanner>(
          items: {for (final b in WBanner.values) b: b.label},
          value: l.banner,
          onPick: (v) => set(l.copyWith(banner: v)),
        ),
      ),
      _Row(
        'Poster size',
        child: _Choices<WPosterSize>(
          items: {for (final p in WPosterSize.values) p: p.label},
          value: l.posters,
          onPick: (v) => set(l.copyWith(posters: v)),
        ),
      ),
      _Row(
        'Names under posters',
        child: _Switch(
          label: 'Names under posters',
          on: l.names,
          onChanged: (v) => set(l.copyWith(names: v)),
        ),
      ),
      if (!isTv)
        _Row(
          'Info card on hover',
          child: _Choices<int>(
            items: const {0: 'Off', 1000: '1 s', 1500: '1.5 s', 2000: '2 s', 3000: '3 s'},
            value: l.hoverAfter.inMilliseconds,
            onPick: (v) => set(l.copyWith(hoverAfter: Duration(milliseconds: v))),
          ),
        ),
      _Row(
        'Corners',
        child: _Choices<WCorners>(
          items: {for (final c in WCorners.values) c: c.label},
          value: l.corners,
          onPick: (v) => set(l.copyWith(corners: v)),
        ),
      ),
      const _HomeRows(),
    ];
    final list = ListView(padding: const EdgeInsets.only(bottom: 48), children: rows);
    if (MediaQuery.sizeOf(context).width < 1280) return list;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: list),
        const SizedBox(width: 28),
        Padding(
          padding: const EdgeInsets.only(top: 74),
          child: _Preview(look: l),
        ),
      ],
    );
  }
}

/// A small Home that changes as the choices do.
class _Preview extends StatelessWidget {
  const _Preview({required this.look});
  final WatchLook look;
  @override
  Widget build(BuildContext context) {
    final r = look.posterRadius * 0.6;
    final w = 52 * look.posters.scale;
    return SizedBox(
      width: 380,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              height: 280,
              color: look.background,
              child: Stack(
                children: [
                  if (look.banner != WBanner.off) ...[
                    Positioned(
                      right: 0,
                      top: 0,
                      width: 290,
                      height: 170,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(center: const Alignment(0.4, -0.3), radius: 1.1, colors: [const Color(0xFF7A4A2C), const Color(0xFF3A2014), look.background]),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      bottom: 110,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [look.background, look.background.withValues(alpha: 0.5), look.background.withValues(alpha: 0)], stops: const [0, 0.45, 0.8]),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      top: 62,
                      child: Text('LOW TIDE', style: wt(22, w: FontWeight.w800)),
                    ),
                    Positioned(
                      left: 18,
                      top: 100,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(color: look.accent.color, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          'Play',
                          style: wt(11, w: FontWeight.w700, c: look.accent.onColor),
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    left: 18,
                    top: look.banner == WBanner.off ? 30 : 160,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < 5; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: w,
                                  height: w * 1.5,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(r),
                                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2D2D2D), Color(0xFF1A1A1A)]),
                                    border: i == 0 ? Border.all(color: look.accent.color, width: 2) : null,
                                  ),
                                ),
                                if (look.names) ...[
                                  const SizedBox(height: 4),
                                  Container(
                                    width: w * 0.8,
                                    height: 6,
                                    decoration: BoxDecoration(color: W0.variant, borderRadius: BorderRadius.circular(3)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text('Every change shows here and on every Movies & Shows page right away.', style: wt(13, c: W0.text3)),
        ],
      ),
    );
  }
}

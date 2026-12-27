import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/watch_collections.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/stream_badges.dart';
import '../../core/data/profile_data.dart';
import '../../core/data/title_data.dart';
import '../../core/data/tracking_data.dart';
import '../../core/sources/trakt.dart' show TraktCode;
import '../../core/updates.dart';
import '../../ui/net_image.dart' show netImageDir;
import '../../core/addons/stream_trim.dart';
import '../../core/data/subtitle_langs_data.dart' show subMostPref;
import '../../core/data/watch_look_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/downloads/downloader.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_collections_edit.dart';
import 'watch_continue.dart' show watchContinueStylePref;
import 'watch_grid.dart' show watchSearchNamesPref;
import 'watch_addons.dart';
import 'watch_ratings.dart' show MdbListKeyRow;
import 'watch_sub_langs.dart' show arrangeSubLangs;
import 'watch_download_play.dart' show openFolder, pickFolder;
import '../../core/sync/vesper_account.dart';
import 'watch_account.dart';
import 'watch_edit_profile.dart';
import 'watch_profiles.dart';
import 'watch_soon.dart';

part 'watch_settings_downloads.dart';
part 'watch_settings_more.dart';
part 'watch_settings_play.dart';

/// What Play does: straight to the best ready stream (the default), the same
/// source as last time, or the streams page to pick. Read by watch_go.dart.
const watchAutoplayPref = 'watch.autoplay';
const watchAutoplayChoices = {'first': 'First addon in my list', 'firstbest': 'First addon, best quality', 'best': 'Best ready stream', 'last': 'Same as last time', 'off': 'Off, I pick'};

/// What clicking a film's poster does: open its page (the default), or play
/// it at once, as Play does (the owner's ask, 2026-11-09). A series always
/// opens its page, where the episode is chosen.
const watchClickPref = 'watch.click';
const watchClickChoices = {'page': 'Open its page', 'play': 'Play it'};

enum WatchSettingsTab { you, look, addons, media, services, downloads, system }

/// One part of Movies' settings by itself, for Lumen's own Settings on a PC, where
/// they sit under Movies (the owner's ask, 2026-12-02). Each part scrolls on its own.
Widget watchSettingsPart(WatchSettingsTab t) => switch (t) {
  WatchSettingsTab.look => const _Look(),
  WatchSettingsTab.addons => const WatchAddons(inset: EdgeInsets.fromLTRB(0, 0, 0, 48)),
  WatchSettingsTab.you => const _You(),
  WatchSettingsTab.media => const _Media(),
  WatchSettingsTab.services => const _Services(),
  WatchSettingsTab.system => const _System(),
  WatchSettingsTab.downloads => const _Downloads(),
};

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
  // On a TV the tabs and the page are two columns: OK on a tab goes into its
  // page, and Left comes back to the tab (the owner's Google TV, 2026-11-11).
  final _tabsPane = FocusScopeNode(debugLabel: 'watch settings tabs');
  final _bodyPane = FocusScopeNode(debugLabel: 'watch settings page');

  bool _inBody = false;
  void _bodyFocus() {
    if (_bodyPane.hasFocus != _inBody && mounted) setState(() => _inBody = _bodyPane.hasFocus);
  }

  @override
  void initState() {
    super.initState();
    _bodyPane.addListener(_bodyFocus);
  }

  @override
  void dispose() {
    _bodyPane.removeListener(_bodyFocus);
    _tabsPane.dispose();
    _bodyPane.dispose();
    super.dispose();
  }

  void _intoBody() {
    final hit = tvStartIn(_bodyPane);
    if (hit != null) tvReveal(hit);
  }

  void _pick(WatchSettingsTab t) {
    setState(() => _tab = t);
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _intoBody();
      });
    }
  }

  static const _names = {
    WatchSettingsTab.you: ('You', Icons.person_rounded),
    WatchSettingsTab.look: ('Look', Icons.palette_rounded),
    WatchSettingsTab.addons: ('Addons', Icons.extension_rounded),
    WatchSettingsTab.media: ('Media', Icons.play_arrow_rounded),
    WatchSettingsTab.services: ('Services', Icons.link_rounded),
    WatchSettingsTab.downloads: ('Downloads', Icons.download_rounded),
    WatchSettingsTab.system: ('System', Icons.settings_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final top = isTv ? tvSafe.top + 8 : W0.top;
    final side = W0.side(context);
    final narrow = MediaQuery.sizeOf(context).width < 900;
    final nav = [
      for (final t in WatchSettingsTab.values)
        if (!isTv || t != WatchSettingsTab.downloads) _NavKey(_names[t]!.$1, icon: _names[t]!.$2, on: t == _tab, onTap: () => _pick(t)),
    ];
    final body = switch (_tab) {
      WatchSettingsTab.look => const _Look(),
      WatchSettingsTab.addons => const WatchAddons(inset: EdgeInsets.fromLTRB(0, 0, 0, 48)),
      WatchSettingsTab.you => const _You(),
      WatchSettingsTab.media => const _Media(),
      WatchSettingsTab.services => const _Services(),
      WatchSettingsTab.system => const _System(),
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
            Expanded(child: isTv ? FocusScope(node: _bodyPane, child: body) : body),
          ],
        ),
      );
    }
    // Back inside a page goes back to its tab first (the owner, 2026-11-11).
    return TvBackScope(
      active: isTv && _inBody,
      onBack: _tabsPane.requestFocus,
      child: Padding(
      padding: EdgeInsets.fromLTRB(side, top, side, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TvPane(
            node: _tabsPane,
            onRight: _intoBody,
            onLeft: () => tvNav.toBar?.call(),
            child: SizedBox(
              width: 200,
              child: TvStart(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: nav),
              ),
            ),
          ),
          const SizedBox(width: 28),
          Expanded(child: TvPane(node: _bodyPane, onLeft: _tabsPane.requestFocus, child: TvRows(child: body))),
        ],
      ),
    ),
    );
  }
}

class _NavKey extends StatelessWidget {
  const _NavKey(this.label, {required this.icon, required this.on, required this.onTap});
  final IconData icon;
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: on ? W0.accent : W0.text3),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: wt(15, w: FontWeight.w600, c: on ? W0.text : W0.text2),
              ),
            ),
          ],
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
    decoration: BoxDecoration(color: context.dependOnInheritedWidgetOfExactType<_Inner>() == null ? W0.raised : W0.card, borderRadius: BorderRadius.circular(14)),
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

/// Rows inside Media's open parts, a shade lighter than the part around them.
class _Inner extends InheritedWidget {
  const _Inner({required super.child});
  @override
  bool updateShouldNotify(_Inner old) => false;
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

class _Look extends StatefulWidget {
  const _Look();
  @override
  State<_Look> createState() => _LookState();
}

class _LookState extends State<_Look> {
  bool _collections = false;

  @override
  Widget build(BuildContext context) {
    if (_collections) return WatchCollectionsPage(onBack: () => setState(() => _collections = false));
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
      const _BannerFrom(),
      _Row(
        'Continue watching',
        about: 'Wide pictures of where you stopped, or posters like the rows below',
        child: _Choices<String>(
          items: const {'wide': 'Wide', 'poster': 'Poster'},
          value: s.watchPref(watchContinueStylePref) == 'poster' ? 'poster' : 'wide',
          onPick: (v) => s.setWatchPref(watchContinueStylePref, v),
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
        about: 'On Home, in rows and lists',
        child: _Switch(
          label: 'Names under posters',
          on: l.names,
          onChanged: (v) => set(l.copyWith(names: v)),
        ),
      ),
      // apart from the rows', as the owner asked (2026-12-02): Search's grid can show them or not on its own
      _Row(
        'Names under posters in Search',
        about: 'Search shows its posters close together in a grid',
        child: _Switch(
          label: 'Names under posters in Search',
          on: s.watchPref(watchSearchNamesPref) == '1',
          onChanged: (v) => s.setWatchPref(watchSearchNamesPref, v ? '1' : '0'),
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
      _Row(
        'Hide films not out yet',
        about: 'Films whose poster says Coming soon or Coming to cinemas leave Home',
        child: _Switch(label: 'Hide films not out yet', on: s.hideSoon, onChanged: (v) => s.setWatchPref(watchHideSoonPref, v ? '1' : '0')),
      ),
      _Row(
        'Collections',
        about: '${s.watchCollections.length} on Home: rows of folder cards. Make, edit and order them',
        child: WPill('Manage', icon: Icons.folder_copy_rounded, onTap: () => setState(() => _collections = true)),
      ),
      const _Badges(),
      // A PC arranges rows on Home itself, beside the page, to see them change.
      if (isTv)
        const _HomeRows()
      else
        _Row(
          'Home rows',
          about: 'Show, hide, rename and order them on Home, and watch it change as you go',
          child: WPill('Customize on Home', icon: Icons.tune_rounded, onTap: () => context.go('/watch?customize=1')),
        ),
    ];
    final list = ListView(padding: const EdgeInsets.only(bottom: 48), children: rows);
    // The small Home beside the choices only where both have room; the choices never squeezed (the owner, 2026-12-02).
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth < 1040 ? list : Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: list),
        const SizedBox(width: 28),
        Padding(
          padding: const EdgeInsets.only(top: 74),
          child: _Preview(look: l),
        ),
      ],
    ),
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

/// Look, Banner from: the first row on Home, every row in turn, or one row.
class _BannerFrom extends StatelessWidget {
  const _BannerFrom();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (s.watchLook.banner == WBanner.off) return const SizedBox.shrink();
    final rows = [
      for (final r in s.homeRowChoices())
        if (!r.hidden) r,
    ];
    final names = {'': 'First row on Home', '*': 'All rows, mixed', for (final r in rows) r.key: '${r.title} · ${r.addon}'};
    final now = names.containsKey(s.heroFrom) ? s.heroFrom : '';
    return _Row(
      'Banner from',
      about: 'Which catalog the big title at the top of Home comes from',
      child: PopupMenuButton<String>(
        tooltip: 'Banner from',
        color: W0.card,
        initialValue: now,
        onSelected: (v) => s.setWatchPref(watchHeroPref, v),
        itemBuilder: (_) => [
          for (final e in names.entries)
            PopupMenuItem(
              value: e.key,
              child: Text(
                e.value,
                style: wt(14, w: e.key == now ? FontWeight.w700 : FontWeight.w500, c: e.key == now ? W0.text : W0.text2),
              ),
            ),
        ],
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: W0.variant, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  names[now]!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(13, w: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more_rounded, size: 18, color: W0.text2),
            ],
          ),
        ),
      ),
    );
  }
}

/// Look, Badges: the tags on each source in the player's Sources (4K, HDR,
/// Atmos, the size), and the person's own rules as JSON, first.
class _Badges extends StatefulWidget {
  const _Badges();
  @override
  State<_Badges> createState() => _BadgesState();
}

class _BadgesState extends State<_Badges> {
  final _from = TextEditingController();
  String? _note;
  bool _busy = false;

  @override
  void dispose() {
    _from.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = context.storeOnce;
    if (_from.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final n = await s.loadBadges(_from.text);
      _from.clear();
      _note = '$n badge${n == 1 ? '' : 's'} read.';
    } on Object catch (e) {
      _note = e is FormatException ? e.message : 'That did not read as badges.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final own = s.badgeJson.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Badges on sources', style: wt(15, w: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text('4K, HDR, Vision, Atmos, 5.1 and the size, on each source in Sources', style: wt(12.5, c: W0.text3)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _Switch(label: 'Badges on sources', on: s.badgesOn, onChanged: (v) => setState(() => s.badgesOn = v)),
            ],
          ),
          if (s.badgesOn) ...[
            const SizedBox(height: 14),
            Text(own ? 'Your own badges are in use, before Lumen\'s.' : 'Your own badges: a JSON file\'s path, a web address to one, or the JSON itself.', style: wt(13, c: W0.text2)),
            const SizedBox(height: 4),
            Text('[{"pattern": "remux", "label": "REMUX", "color": "#D4A84A"}]   ·   {"builtIn": false, "badges": [...]} uses only yours', style: wt(12, c: W0.text3)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _from,
                    style: wt(14),
                    maxLines: 1,
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: W0.variant,
                      hintText: r'C:\Users\you\badges.json, https://… or [ … ]',
                      hintStyle: wt(13.5, c: W0.text3),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                WPill(_busy ? 'Reading' : 'Load', icon: Icons.download_rounded, onTap: _busy ? null : _load),
                if (own) ...[
                  const SizedBox(width: 8),
                  WPill(
                    'Remove mine',
                    onTap: () => setState(() {
                      s.clearBadges();
                      _note = 'Back to Lumen\'s badges.';
                    }),
                  ),
                ],
              ],
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_note!, style: wt(13, c: W0.text2)),
              ),
          ],
        ],
      ),
    );
  }
}

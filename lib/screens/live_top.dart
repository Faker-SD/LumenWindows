import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/explore_data.dart';
import '../core/data/for_you_data.dart' show forYouGroup;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show TvMenu;
import 'live_explore.dart' show foldMark;
import 'live_country_menu.dart';
import 'live_side.dart';

/// Live's layout as the phone's (the owner, 2026-12-21): Countries, Categories and Favorites at the top, the cards
/// of the one picked under them (a country with its flag and how many channels), the picked card's groups as
/// pills. The column at the left stays as the other choice ([livePrefTop]).
const livePrefTop = 'live.layout';

class LiveTopBar extends StatefulWidget {
  const LiveTopBar({super.key, required this.side, required this.view, required this.onPick, this.onCustomized});
  final LiveSide side;

  /// Countries or groups shown or hidden in Customize: the list read again.
  final VoidCallback? onCustomized;
  final ChannelView view;
  final ValueChanged<ChannelView> onPick;
  @override
  State<LiveTopBar> createState() => _LiveTopBarState();
}

class _LiveTopBarState extends State<LiveTopBar> {
  int? _tab;

  // Move, from a country's right-click (the owner, 2026-12-22: one place at a time was hard): the card dragged
  // anywhere with the mouse, or carried with ← →; Enter, Escape or a click on it ends it.
  String? _moving;
  final _moveFocus = FocusNode(debugLabel: 'country move');
  final _movingKey = GlobalKey();

  @override
  void dispose() {
    _moveFocus.dispose();
    super.dispose();
  }

  void _startMove(String key) {
    setState(() => _moving = key);
    _moveFocus.requestFocus();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Drag the country where you want it, or use ← and →. Enter or Escape when done.')));
  }

  void _stopMove() {
    if (_moving == null) return;
    setState(() => _moving = null);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  void _moveTo(String key, int to) {
    moveCountry(context.storeOnce, key, to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _movingKey.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 120));
      final c2 = _movingKey.currentContext;
      if (c2 != null && c2.mounted) Scrollable.ensureVisible(c2, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart, duration: const Duration(milliseconds: 120));
    });
  }

  KeyEventResult _moveKey(FocusNode _, KeyEvent e) {
    final key = _moving;
    if (key == null || e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.select) {
      _stopMove();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final list = foldGroups(widget.side.groups).where((u) => u.$1?.country != null).toList();
      final at = list.indexWhere((u) => u.$1?.key == key);
      final to = at + (k == LogicalKeyboardKey.arrowLeft ? -1 : 1);
      if (at >= 0 && to >= 0 && to < list.length) _moveTo(key, to);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _countryCard(BuildContext context, (Fold?, List<Row0>) u, int i, ChannelView v) {
    final f = u.$1!, key = f.key, moving = _moving == key;
    Widget card = _card(
      context,
      lead: _flag(f),
      name: moving ? '◀ ${_nice(f.name)} ▶' : _nice(f.name),
      n: _count(u.$2),
      on: moving || _lit(u, v),
      tap: moving ? _stopMove : () => _open(u),
      menu: (c) => openCountryMenu(c, key, onMove: () => _startMove(key)),
    );
    if (moving) {
      card = Draggable<String>(
        key: _movingKey,
        data: key,
        feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.9, child: SizedBox(width: 152, height: 132, child: card))),
        childWhenDragging: Opacity(opacity: 0.3, child: card),
        child: card,
      );
    }
    if (_moving == null) return card;
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != key,
      onAcceptWithDetails: (d) => _moveTo(d.data, i),
      builder: (c, over, _) => over.isEmpty
          ? card
          : DecoratedBox(decoration: BoxDecoration(border: Border(left: BorderSide(color: context.accent, width: 3))), child: card),
    );
  }

  @override
  void initState() {
    super.initState();
    // the first country picked as Live opens, as the phone's
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // not over a country picked on Home (the owner, 2026-12-22: Portugal opened France)
      if (!mounted || !widget.view.isAll || liveOpenCountry.value != null) return;
      final first = foldGroups(widget.side.groups).where((u) => u.$1?.country != null).firstOrNull;
      if (first != null) _open(first);
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final folds = foldGroups(widget.side.groups);
    final countries = [for (final u in folds) if (u.$1?.country != null) u];
    final other = [for (final u in folds) if (u.$1?.country == null) u];
    // the tab of what's showing, until one is picked
    final tab = _tab ?? (v.starred || v.recent || v.myGroup != null || v.isAll ? 2 : other.any((u) => _lit(u, v)) ? 1 : 0);
    final lit = folds.where((u) => _lit(u, v)).firstOrNull;
    Widget key(int i, IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tag(label, icon: icon, on: tab == i, onTap: () => setState(() => _tab = i)),
    );
    final cards = <Widget>[
      if (tab == 0)
        for (final (i, u) in countries.indexed) _countryCard(context, u, i, v),
      if (tab == 1)
        for (final u in other) _card(context, icon: Icons.live_tv_rounded, name: u.$1?.name ?? '${u.$2.single['name']}', n: _count(u.$2), on: _lit(u, v), tap: () => _open(u)),
      if (tab == 2) ...[
        _card(context, icon: Icons.apps_rounded, name: 'All channels', n: widget.side.all, on: v.isAll, tap: () => widget.onPick(const ChannelView())),
        _card(context, icon: Icons.star_rounded, name: 'Starred', n: widget.side.starred, on: v.starred, tap: () => widget.onPick(const ChannelView(starred: true))),
        _card(context, icon: Icons.history_rounded, name: 'Recently watched', n: widget.side.recent, on: v.recent, tap: () => widget.onPick(const ChannelView(recent: true))),
        if (widget.side.forYou case final n?) _card(context, icon: Icons.near_me_rounded, name: 'For You', n: n, on: v.myGroup == forYouGroup, tap: () => widget.onPick(const ChannelView(myGroup: forYouGroup))),
      ],
    ];
    // the picked country's groups, as pills under the cards
    final pills = lit == null || lit.$1 == null || lit.$2.length < 2
        ? const <Widget>[]
        : [
            Padding(padding: const EdgeInsets.only(right: 8), child: Tag('All', on: v.group == null, onTap: () => widget.onPick(ChannelView(where: foldWhere(lit.$1!, lit.$2))))),
            for (final g in lit.$2)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Tag(_groupName('${g['name']}'), on: v.group == g['id'], onTap: () => widget.onPick(ChannelView(group: g['id'] as int, where: foldWhere(lit.$1!, lit.$2)))),
              ),
          ];
    return Focus(
      focusNode: _moveFocus,
      onKeyEvent: _moveKey,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          key(0, Icons.public_rounded, 'Countries'),
          key(1, Icons.live_tv_rounded, 'Categories'),
          key(2, Icons.star_rounded, 'Favorites'),
          // which countries show, and which groups inside each (the owner, 2026-12-21)
          if (!widget.side.kids) Tag('Customize', icon: Icons.tune_rounded, onTap: () => _customize(context)),
        ]),
        const SizedBox(height: 8),
        // taken with the mouse and pulled, as well as the wheel and the arrows (the owner, 2026-12-21: it didn't drag);
        // room over and under each card, so the ring of the one under the mouse goes all the way round
        _draggable(SizedBox(height: 144, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2), children: cards))),
        if (pills.isNotEmpty) ...[
          const SizedBox(height: 6),
          _draggable(SizedBox(height: 46, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2), children: pills))),
        ],
        const SizedBox(height: 12),
      ],
      ),
    );
  }

  static Widget _draggable(Widget child) => ScrollConfiguration(
    behavior: const MaterialScrollBehavior().copyWith(dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad}),
    child: child,
  );

  Future<void> _customize(BuildContext context) async {
    await showDialog<void>(context: context, builder: (_) => const _Customize());
    widget.onCustomized?.call();
  }

  static bool _lit((Fold?, List<Row0>) u, ChannelView v) =>
      u.$1 == null ? v.group == u.$2.single['id'] && v.where == null : foldKeyOf(v.where) == u.$1!.key;

  void _open((Fold?, List<Row0>) u) {
    final f = u.$1;
    widget.onPick(f == null ? ChannelView(group: u.$2.single['id'] as int) : ChannelView(where: foldWhere(f, u.$2)));
  }

  // the country's flag large on its card (the owner, 2026-12-21: bigger flags)
  static Widget _flag(Fold f) {
    final url = f.flagUrl;
    if (url == null) return foldMark(f, size: 30);
    return ClipRRect(borderRadius: BorderRadius.circular(5), child: SizedBox(width: 54, height: 36, child: Art(url, cache: 160, fit: BoxFit.cover, fallback: const SizedBox())));
  }

  static int _count(List<Row0> l) => l.fold<int>(0, (t, x) => t + ((x['n'] as int?) ?? 0));

  // UNITED STATES → United States
  static String _nice(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' ');

  // US| ENTERTAINMENT → Entertainment: the country is already said by the card
  static String _groupName(String s) {
    final m = RegExp(r'^[^|:\]]{1,6}[|:\]]\s*').firstMatch(s);
    return _nice(m == null ? s : s.substring(m.end));
  }

  Widget _card(BuildContext context, {Widget? lead, IconData? icon, required String name, required int n, required bool on, required VoidCallback tap, void Function(BuildContext)? menu}) {
    final card = _plainCard(context, lead: lead, icon: icon, name: name, n: n, on: on, tap: tap);
    if (menu == null) return card;
    // right-click, or the remote's menu key: as the TV's long press
    return Builder(builder: (c) => TvMenu(onMenu: () => menu(c), child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTap: () => menu(c), child: card)));
  }

  Widget _plainCard(BuildContext context, {Widget? lead, IconData? icon, required String name, required int n, required bool on, required VoidCallback tap}) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: SizedBox(
      width: 142,
      child: Card0(
        onTap: tap,
        radius: 14,
        color: on ? context.accent.withValues(alpha: 0.28) : Ink0.panel,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(height: 38, child: Center(child: lead ?? Icon(icon, size: 30, color: on ? context.accent : Colors.white70))),
            const SizedBox(height: 2),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w700)),
            Text('$n channels', style: ts(11.5, c: Ink0.dim)),
          ]),
        ),
      ),
    ),
  );
}


/// Customize: every country with a switch (all its groups shown or hidden), opening to its groups, each with its own
/// switch. Hidden groups are the same ones Edit channels and Settings hide.
class _Customize extends StatefulWidget {
  const _Customize();
  @override
  State<_Customize> createState() => _CustomizeState();
}

class _CustomizeState extends State<_Customize> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // in the order Live shows them, not by name (the owner, 2026-12-21); a country all hidden at the end
    final shown = s.categories('live');
    s.rankGroups(shown);
    final hidden = s.hiddenGroups();
    final off = {for (final g in hidden) g['id'] as int};
    final units = foldGroups([...shown, ...hidden]);
    final folds = units.where((u) => u.$1?.country != null).toList();
    void set(Iterable<int> ids, bool show) => setState(() => show ? s.restoreGroups(ids) : s.hideGroups(ids));
    // a country one place up or down among the countries, its groups with it
    void move(int k, int by) {
      final j = k + by;
      if (j < 0 || j >= folds.length) return;
      final a = units.indexOf(folds[k]), b = units.indexOf(folds[j]);
      final all = [...units];
      final x = all[a];
      all[a] = all[b];
      all[b] = x;
      setState(() => s.setGroupOrder([for (final (_, list) in all) for (final g in list) g['id'] as int]));
    }
    return Dialog(
      backgroundColor: Ink0.bg,
      child: SizedBox(
        width: 640,
        height: 620,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Customize', style: ts(22, w: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('Switch a country off to hide it, move it with the arrows. Open one to hide only some of its groups.', style: ts(13, c: Ink0.dim)),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(children: [
                for (final (k, u) in folds.indexed) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: SizedBox(width: 36, height: 24, child: LiveTopBarFlag(u.$1!)),
                    title: Text(_nicer(u.$1!.name), style: ts(15, w: FontWeight.w600)),
                    subtitle: Text('${u.$2.where((g) => !off.contains(g['id'])).length} of ${u.$2.length} groups shown', style: ts(12, c: Ink0.dim)),
                    onTap: () => setState(() => _open = _open == u.$1!.key ? null : u.$1!.key),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'Up', visualDensity: VisualDensity.compact, onPressed: k == 0 ? null : () => move(k, -1), icon: const Icon(Icons.keyboard_arrow_up_rounded)),
                      IconButton(tooltip: 'Down', visualDensity: VisualDensity.compact, onPressed: k == folds.length - 1 ? null : () => move(k, 1), icon: const Icon(Icons.keyboard_arrow_down_rounded)),
                      Icon(_open == u.$1!.key ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Ink0.dim),
                      Switch(activeTrackColor: context.accent, activeThumbColor: Colors.white, value: u.$2.any((g) => !off.contains(g['id'])), onChanged: (v) => set([for (final g in u.$2) g['id'] as int], v)),
                    ]),
                  ),
                  if (_open == u.$1!.key)
                    for (final g in u.$2)
                      Padding(
                        padding: const EdgeInsets.only(left: 44),
                        child: SwitchListTile(
                          dense: true,
                          activeTrackColor: context.accent,
                          activeThumbColor: Colors.white,
                          title: Text('${g['name']}', style: ts(13.5)),
                          value: !off.contains(g['id']),
                          onChanged: (v) => set([g['id'] as int], v),
                        ),
                      ),
                ],
              ]),
            ),
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
          ]),
        ),
      ),
    );
  }

  static String _nicer(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' ');
}

/// A country's flag, small, for lists.
class LiveTopBarFlag extends StatelessWidget {
  const LiveTopBarFlag(this.f, {super.key});
  final Fold f;
  @override
  Widget build(BuildContext context) {
    final url = f.flagUrl;
    if (url == null) return foldMark(f);
    return ClipRRect(borderRadius: BorderRadius.circular(3), child: Art(url, cache: 96, fit: BoxFit.cover, fallback: const SizedBox()));
  }
}

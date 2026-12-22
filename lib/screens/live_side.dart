import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/explore_data.dart';
import '../core/data/for_you_data.dart';
import '../core/data/my_group_data.dart';
import '../core/data/profile_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/reorder.dart';
import '../ui/tv.dart';
import 'channel_dialogs.dart';
import 'channel_menu.dart';
import 'live_arrange.dart';
import 'live_country_menu.dart';
import 'live_explore.dart';
import 'live_group_country.dart';

/// Bumped when Live is pressed in the side menu while Live is already open.
final liveAgain = ValueNotifier(0);

/// A country to open Live TV on, set by Home's Browse by Country; taken once.
final liveOpenCountry = ValueNotifier<String?>(null);

/// A side menu item pressed while its page is open. Live goes back to All
/// channels, with the filter cleared.
void pressedAgain(BuildContext context, String path) {
  if (path == '/live') liveAgain.value++;
}

const _shelfH = 42.0;

/// Sidebar counts cost a table scan each, so they load once per store change.
class LiveSide {
  LiveSide(Store s) : this._(s, _ranked(s));

  // The groups in the sidebar's order, which the whole list then follows.
  static List<Row0> _ranked(Store s) {
    final g = s.categories('live');
    s.rankGroups(g);
    return g;
  }

  LiveSide._(Store s, this.groups)
    : all = s.channelTotal(const ChannelView()),
      starred = s.channelTotal(const ChannelView(starred: true)),
      recent = s.channelTotal(const ChannelView(recent: true)),
      mine = s.myGroups(),
      sources = s.sql('SELECT count(*) n FROM source').first['n'] as int,
      kids = s.kidsMode,
      forYou = s.hasForYou ? s.channelTotal(const ChannelView(myGroup: forYouGroup)) : null;
  final int all;
  final int starred;
  final int recent;
  final List<Row0> groups;
  final List<Row0> mine;
  final int sources;
  final bool kids;

  /// Null on a profile without For You, such as Kids.
  final int? forYou;
}

class LiveSidebar extends StatefulWidget {
  const LiveSidebar({super.key, required this.side, required this.view, required this.onPick, this.width = 232});
  final double width;
  final LiveSide side;
  final ChannelView view;
  final ValueChanged<ChannelView> onPick;
  @override
  State<LiveSidebar> createState() => _LiveSidebarState();
}

class _LiveSidebarState extends State<LiveSidebar> {
  bool _arranging = false;

  // Folds opened to their groups. Kept while the app runs, so coming back to
  // Live finds them as left, and closed again when the app starts.
  static final _open = <String>{};
  int? _opened;
  String? _litOpened;


  void _flip(String key) {
    setState(() => _open.contains(key) ? _open.remove(key) : _open.add(key));
  }
  final _scroll = ScrollController();
  late final _edge = EdgeScroll(_scroll);

  @override
  void dispose() {
    _edge.stop();
    _scroll.dispose();
    super.dispose();
  }

  // A group is dragged onto another to take its place. The order is saved at
  // once, the same order Arrange groups keeps and the Guide follows.
  // A drop in the list, read as the folds show it: a country (f:KEY) or a loose
  // group moves as one block to the block it lands on; a group inside a country
  // moves only among that country's groups, since its name makes it that country's.
  void _moveGroup(String from, String to) {
    final units = foldGroups(side.groups);
    int unitOf(String id) => id.startsWith('f:') ? units.indexWhere((u) => u.$1?.key == id.substring(2)) : units.indexWhere((u) => u.$2.any((g) => '${g['id']}' == id));
    final (a, b) = (unitOf(from), unitOf(to));
    if (a < 0 || b < 0) return;
    if (!from.startsWith('f:') && units[a].$1 != null) {
      if (a != b || to.startsWith('f:')) {
        return tellUndo(context, 'A group stays with its country. Use Country… on it to move it to another one.');
      }
      final list = units[a].$2;
      final ids = movedTo([for (final g in list) '${g['id']}'], from, to);
      list.sort((x, y) => ids.indexOf('${x['id']}').compareTo(ids.indexOf('${y['id']}')));
    } else {
      if (a == b) return;
      units.insert(b, units.removeAt(a));
    }
    context.storeOnce.setGroupOrder([for (final (_, list) in units) for (final g in list) g['id'] as int]);
  }
  LiveSide get side => widget.side;
  ChannelView get view => widget.view;
  ValueChanged<ChannelView> get onPick => widget.onPick;

  // A TV has no dragging, so it gets the list with Top, Up and Down instead.
  void _arrange() => isTv ? showGroupOrder(context) : setState(() => _arranging = true);

  // Offered until a Sports group exists. A Kids profile makes no groups.
  bool get _offerSports => !side.kids && !side.mine.any((g) => '${g['name']}'.toLowerCase() == 'sports');

  void _makeSports() => onPick(ChannelView(myGroup: context.storeOnce.makeSportsGroup()));

  // Live sports now sits at the very top and is filled fresh each time it opens,
  // so it is kept out of the list of your own groups below.
  int? get _liveId => side.mine.where((g) => g['name'] == liveSportsGroup).firstOrNull?['id'] as int?;
  List<Row0> get _mine => [for (final g in side.mine) if (g['name'] != liveSportsGroup) g];
  // The group opens at once with what it held, and fills from the games on
  // now when their feeds, found on another isolate, are in.
  void _openLiveSports() {
    final s = context.storeOnce;
    final id = s.newMyGroup(liveSportsGroup)!;
    onPick(ChannelView(myGroup: id));
    unawaited(s.refillLiveSportsAway(id));
  }

  Widget _top(BuildContext context, int i) {
    final mine = _mine;
    if (i == 0) {
      final id = _liveId;
      final n = id == null ? null : side.mine.firstWhere((g) => g['id'] == id)['n'] as int;
      return _Shelf(liveSportsGroup, n, Icons.sensors_rounded, on: id != null && view.myGroup == id, onTap: _openLiveSports);
    }
    i -= 1;
    // Every group by country and kind, as one list.
    if (i == 0) return _Shelf('Explore', null, Icons.travel_explore_rounded, on: view.where != null, onTap: () => showExplore(context, onPick));
    i -= 1;
    if (i == 0) return _Shelf('New group', null, Icons.add_rounded, on: false, onTap: () => showNameGroup(context));
    if (_offerSports) {
      if (i == 1) return _Shelf('Make a Sports group', null, Icons.emoji_events_outlined, on: false, onTap: _makeSports);
      i -= 1;
    }
    if (i == 1) return const _Head('Lists');
    // For You leads the lists, on a profile that has it.
    if (side.forYou != null) {
      if (i == 2) return _Shelf('For You', side.forYou, Icons.near_me_rounded, on: view.myGroup == forYouGroup, onTap: () => onPick(const ChannelView(myGroup: forYouGroup)));
      if (i > 2) i -= 1;
    }
    switch (i) {
      case 2:
        return _Shelf('All channels', side.all, Icons.apps_rounded, on: view.isAll, onTap: () => onPick(const ChannelView()));
      case 3:
        return _Shelf('Starred', side.starred, Icons.star_rounded, on: view.starred, onTap: () => onPick(const ChannelView(starred: true)));
      case 4:
        return _Shelf('Recently watched', side.recent, Icons.history_rounded, on: view.recent, onTap: () => onPick(const ChannelView(recent: true)));
    }
    // Then your groups, right above the channel groups, newest first.
    i -= 5;
    if (mine.isNotEmpty) {
      if (i == 0) return const _Head('My groups');
      i -= 1;
      if (i < mine.length) {
        final g = mine[i];
        return _Shelf('${g['name']}', g['n'] as int, Icons.folder_special_outlined, on: view.myGroup == g['id'], onTap: () {
          // A group kept from Explore fills again from the groups as they are now.
          final s = context.storeOnce;
          if (s.exploreOf(g['id'] as int) != null) s.refillExplore(g['id'] as int);
          onPick(ChannelView(myGroup: g['id'] as int));
        }, group: g);
      }
    }
    return const _Head('Channel groups');
  }

  @override
  Widget build(BuildContext context) {
    final groups = side.groups;
    final top = 8 + (_offerSports ? 1 : 0) + (side.forYou == null ? 0 : 1) + (_mine.isEmpty ? 0 : _mine.length + 1);
    // A TV has no dragging, and a Kids profile cannot rearrange.
    final drag = !isTv && !side.kids && groups.length > 1;
    // Groups tagged for a country, or 24/7, gather where their first group stood.
    final folds = foldGroups(groups);
    // Going into a group opens its fold once; after that a press can still close it.
    // a country picked from Home: its fold opened, as a press on it does
    if (foldKeyOf(view.where) case final k? when k != _litOpened) {
      _litOpened = k;
      _open.add(k);
    }
    if (view.group != _opened) {
      _opened = view.group;
      for (final (f, list) in folds) {
        if (f != null && list.any((x) => x['id'] == view.group)) _open.add(f.key);
      }
    }
    final rows = <(Fold?, Row0?, List<Row0>)>[
      for (final (f, list) in folds)
        if (f == null)
          (null, list.single, const [])
        else ...[
          (f, null, list),
          if (_open.contains(f.key))
            for (final x in list) (f, x, const []),
        ],
    ];
    // Every row's id as the list shows it, a country as f:KEY.
    final order = [for (final (f, g, _) in rows) g == null ? 'f:${f!.key}' : '${g['id']}'];
    return SizedBox(
      width: widget.width,
      child: Pane0(
        pad: const EdgeInsets.all(8),
        child: _arranging
            ? ArrangeGroups(groups: groups, onDone: () => setState(() => _arranging = false))
            : Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: tvListPad,
              itemExtent: _shelfH,
              itemCount: top + rows.length,
              itemBuilder: (c, i) {
                if (i < top) return _top(c, i);
                final (f, g, mine) = rows[i - top];
                if (g == null) {
                  // A fold: its flag and name, opening to its groups.
                  // A press lights it and lists every channel of its groups, opening it to
                  // them; a press while it is lit and open closes it.
                  final open = _open.contains(f!.key);
                  final lit = foldKeyOf(view.where) == f.key;
                  final shelf = _Shelf(
                    f.name,
                    mine.fold<int>(0, (t, x) => t + (x['n'] as int)),
                    null,
                    on: lit,
                    lead: foldMark(f),
                    trail: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 17, color: Ink0.dim),
                    menu: f.country == null || side.kids ? null : (c) => openCountryMenu(c, f.key),
                    onTap: () {
                      if (lit && open) return _flip(f.key);
                      if (!open) _flip(f.key);
                      if (!lit) onPick(ChannelView(where: foldWhere(f, mine)));
                    },
                  );
                  if (!drag) return shelf;
                  return DragTitle(id: 'f:${f.key}', label: f.name, order: order, edge: _edge, hint: false, onMove: _moveGroup, child: shelf);
                }
                final inner = f != null;
                // Under 24/7 a group keeps its country as a flag.
                final flag = inner && f.country == null ? countryOf('${g['name']}') : null;
                final row = _Shelf(inner ? foldLabel(f, '${g['name']}') : '${g['name']}', g['n'] as int, null, indent: inner ? 18 : 0, lead: flag == null ? null : foldMark(Fold(flag.code, flag.name, country: flag), small: true), on: view.group == g['id'], onTap: () => onPick(ChannelView(group: g['id'] as int)), menu: (c) => _providerMenu(c, g, hide: !side.kids));
                if (!drag) return row;
                return DragTitle(id: '${g['id']}', label: plainLabel('${g['name']}'), order: order, edge: _edge, hint: false, onMove: _moveGroup, child: row);
              },
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (!side.kids && groups.length > 1) fitTag(Tag('Arrange groups', onTap: _arrange)),
                fitTag(Tag('Clean up', onTap: () => showCleanup(context))),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomLeft,
    child: Padding(padding: const EdgeInsets.only(left: 11, bottom: 7), child: Text(text, style: ts(12.5, w: FontWeight.w500, c: Ink0.faint))),
  );
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.label, this.count, this.icon, {required this.on, required this.onTap, this.group, this.menu, this.lead, this.indent = 0, this.trail});
  final String label;

  /// A picture before the name in place of the icon, such as a country's flag.
  final Widget? lead;
  final double indent;

  /// After the count, such as the arrow of a country that folds.
  final Widget? trail;
  final int? count;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;

  /// One of your groups, which has a menu of its own.
  final Row0? group;

  /// A menu of its own for one of the provider's groups.
  final void Function(BuildContext c)? menu;

  @override
  Widget build(BuildContext context) {
    final card = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Card0(
        onTap: onTap,
        instant: true,
        radius: 9,
        color: on ? context.accent.withValues(alpha: 0.2) : Colors.transparent,
        hoverColor: on ? context.accent.withValues(alpha: 0.26) : Ink0.panel,
        pad: EdgeInsets.fromLTRB(11 + indent, 7, 11, 7),
        child: Row(
          children: [
            if (lead != null) ...[lead!, const SizedBox(width: 9)] else if (icon != null) ...[Icon(icon, size: 17, color: on ? context.accent : Ink0.dim), const SizedBox(width: 9)],
            Expanded(child: Text(plainLabel(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: on ? FontWeight.w600 : FontWeight.w400))),
            const SizedBox(width: 6),
            if (count != null) Text('$count', style: ts(12.5, c: on ? Ink0.dim : Ink0.faint)),
            if (trail != null) ...[const SizedBox(width: 4), trail!],
            if (group != null && !isTv) ...[
              const SizedBox(width: 2),
              Tooltip(
                message: 'Group options',
                child: Builder(builder: (c) => GestureDetector(onTap: () => openGroupMenu(c, group!), child: const Icon(Icons.more_horiz_rounded, size: 17, color: Ink0.dim))),
              ),
            ],
          ],
        ),
      ),
    );
    final g = group;
    final m = menu;
    if (g == null && m != null) {
      return Builder(builder: (c) => TvMenu(onMenu: () => m(c), child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTap: () => m(c), child: card)));
    }
    if (g == null) return card;
    return Builder(
      builder: (c) => TvMenu(
        onMenu: () => openGroupMenu(c, g),
        child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTap: () => openGroupMenu(c, g), child: card),
      ),
    );
  }
}

/// Right-click, or the remote's menu key, on one of the provider's groups. It
/// can hide the group, or put all its channels in For You or one of your groups.
Future<void> _providerMenu(BuildContext c, Row0 g, {bool hide = true}) async {
  final s = c.storeOnce;
  final id = g['id'] as int;
  final name = plainLabel('${g['name']}');
  final whole = ChannelView(group: id);
  final run = await showMenuBelow<VoidCallback>(c, [
    if (hide)
      PopupMenuItem(
        value: () {
          s.hideGroups([id]);
          tellUndo(c, 'Hidden $name', undo: () => s.restoreGroups([id]));
        },
        height: 42,
        child: Text('Hide $name', style: ts(14.5)),
      ),
    if (s.hasForYou)
      PopupMenuItem(
        value: () {
          final n = s.addViewToForYou(whole);
          tellUndo(c, n == 0 ? 'Everything in ${plainLabel('${g['name']}')} is already in For You' : 'Added $n ${n == 1 ? 'channel' : 'channels'} to For You');
        },
        height: 42,
        child: Text('Add all to For You', style: ts(14.5)),
      ),
    PopupMenuItem(value: () => showAddToGroup(c, whole: whole), height: 42, child: Text('Add all to a group', style: ts(14.5))),
    PopupMenuItem(value: () => pickGroupCountry(c, '${g['name']}'), height: 42, child: Text('Country…', style: ts(14.5))),
  ]);
  if (run != null && c.mounted) run();
}

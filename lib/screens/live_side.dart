import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/for_you_data.dart';
import '../core/data/group_folds.dart';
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
import 'live_folds.dart';

/// Bumped when Live is pressed in the side menu while Live is already open.
final liveAgain = ValueNotifier(0);

/// A side menu item pressed while its page is open. Live goes back to All
/// channels, with the filter cleared.
void pressedAgain(BuildContext context, String path) {
  if (path == '/live') liveAgain.value++;
}

const _shelfH = 42.0;

/// Sidebar counts cost a table scan each, so they load once per store change.
class LiveSide {
  LiveSide(Store s)
    : all = s.channelTotal(const ChannelView()),
      starred = s.channelTotal(const ChannelView(starred: true)),
      recent = s.channelTotal(const ChannelView(recent: true)),
      groups = s.categories('live'),
      mine = s.myGroups(),
      sources = s.sql('SELECT count(*) n FROM source').first['n'] as int,
      kids = s.kidsMode,
      picked = s.pickedCountries,
      forYou = s.hasForYou ? s.channelTotal(const ChannelView(myGroup: forYouGroup)) : null;
  final int all;
  final int starred;
  final int recent;
  final List<Row0> groups;
  final List<Row0> mine;
  final int sources;
  final bool kids;

  /// Countries picked by hand, by group name.
  final Map<String, String> picked;

  /// The groups gathered into folds by country, 24/7, Relax or a shared tag.
  late final List<SideEntry> entries = foldGroups(groups, picked: picked);

  /// Each group's country, by group id, for the flags on channel rows.
  late final Map<int, Country?> countryByGroup = {for (final g in groups) g['id'] as int: countryOf('${g['name']}', picked: picked)};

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
  final _scroll = ScrollController();
  late final _edge = EdgeScroll(_scroll);

  @override
  void dispose() {
    _edge.stop();
    _scroll.dispose();
    super.dispose();
  }

  // A row is dragged onto another to take its place: a fold moves whole, and a
  // group inside a fold stays in it. The order is saved at once, the same order
  // Arrange groups keeps and the Guide follows.
  void _moveEntry(String from, String to) {
    final ids = moveInFolds(side.entries, from, to);
    if (ids == null) {
      if (!from.startsWith('f:')) tellUndo(context, 'A group stays inside its country. Right-click it and choose Country… to move it to another.');
      return;
    }
    context.storeOnce.setGroupOrder(ids);
  }

  // The groups part of the list: each fold, its groups while it is open, and
  // the groups on their own.
  List<_Row> _rows() {
    final shown = view.where == null ? null : foldKeyOf(view.where);
    return [
      for (final e in side.entries)
        if (e.fold case final f?) ...[
          _Row('f:${f.key}', f.label, fold: f, on: shown == f.key),
          if (openFolds.contains(f.key))
            for (final g in f.groups) _Row('${g['id']}', foldLabel('${g['name']}', f), group: g, inFold: f, on: view.group == g['id']),
        ] else
          _Row('${e.group!['id']}', plainLabel('${e.group!['name']}'), group: e.group, on: view.group == e.group!['id']),
    ];
  }

  // A press on a fold opens it and lists every channel of its groups. A second
  // press while that list shows closes it.
  void _pressFold(Fold f) {
    final shown = foldKeyOf(view.where) == f.key;
    if (shown && openFolds.contains(f.key)) {
      setState(() => openFolds.remove(f.key));
      return;
    }
    setState(() => openFolds.add(f.key));
    onPick(ChannelView(where: foldWhere(f)));
  }

  Widget _row(_Row r) {
    final f = r.fold;
    if (f != null) {
      return Builder(builder: (c) => FoldShelf(f, open: openFolds.contains(f.key), on: r.on, onTap: () => _pressFold(f)));
    }
    final g = r.group!;
    final country = r.inFold == null ? countryOf('${g['name']}', picked: side.picked) : null;
    return _Shelf(
      r.label,
      g['n'] as int,
      null,
      mark: country == null ? null : FlagMark(country, size: 14),
      indent: r.inFold != null,
      on: r.on,
      onTap: () => onPick(ChannelView(group: g['id'] as int)),
      menu: (c) => _providerMenu(c, g, hide: !side.kids),
    );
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
        return _Shelf('${g['name']}', g['n'] as int, Icons.folder_special_outlined, on: view.myGroup == g['id'], onTap: () => onPick(ChannelView(myGroup: g['id'] as int)), group: g);
      }
    }
    return const _Head('Channel groups');
  }

  @override
  Widget build(BuildContext context) {
    final groups = side.groups;
    final top = 7 + (_offerSports ? 1 : 0) + (side.forYou == null ? 0 : 1) + (_mine.isEmpty ? 0 : _mine.length + 1);
    // A TV has no dragging, and a Kids profile cannot rearrange.
    final drag = !isTv && !side.kids && groups.length > 1;
    final rows = _rows();
    final order = [for (final r in rows) r.id];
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
                final r = rows[i - top];
                final row = _row(r);
                if (!drag) return row;
                return DragTitle(id: r.id, label: r.label, order: order, edge: _edge, hint: false, onMove: _moveEntry, child: row);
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

/// One row of the groups part of the list.
class _Row {
  const _Row(this.id, this.label, {this.fold, this.group, this.inFold, this.on = false});
  final String id;
  final String label;
  final Fold? fold;
  final Row0? group;
  final Fold? inFold;
  final bool on;
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.label, this.count, this.icon, {required this.on, required this.onTap, this.group, this.menu, this.mark, this.indent = false});
  final String label;
  final int? count;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;

  /// A flag before the name, for a group whose country is known.
  final Widget? mark;

  /// A group shown inside its fold.
  final bool indent;

  /// One of your groups, which has a menu of its own.
  final Row0? group;

  /// A menu of its own for one of the provider's groups.
  final void Function(BuildContext c)? menu;

  @override
  Widget build(BuildContext context) {
    final card = Padding(
      padding: EdgeInsets.only(bottom: 2, left: indent ? 16 : 0),
      child: Card0(
        onTap: onTap,
        instant: true,
        radius: 9,
        color: on ? context.accent.withValues(alpha: 0.2) : Colors.transparent,
        hoverColor: on ? context.accent.withValues(alpha: 0.26) : Ink0.panel,
        pad: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 17, color: on ? context.accent : Ink0.dim), const SizedBox(width: 9)],
            if (mark != null) ...[SizedBox(width: 24, child: Center(child: mark)), const SizedBox(width: 8)],
            Expanded(child: Text(plainLabel(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: on ? FontWeight.w600 : FontWeight.w400))),
            const SizedBox(width: 6),
            if (count != null) Text('$count', style: ts(12.5, c: on ? Ink0.dim : Ink0.faint)),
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
    if (hide) PopupMenuItem(value: () => showPickCountry(c, '${g['name']}'), height: 42, child: Text('Country…', style: ts(14.5))),
  ]);
  if (run != null && c.mounted) run();
}

import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/explore_data.dart';
import '../core/data/for_you_data.dart' show forYouGroup;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'live_explore.dart' show foldMark;
import 'live_side.dart';

/// Live's layout as the phone's (the owner, 2026-12-21): Countries, Categories and Favorites at the top, the cards
/// of the one picked under them (a country with its flag and how many channels), the picked card's groups as
/// pills. The column at the left stays as the other choice ([livePrefTop]).
const livePrefTop = 'live.layout';

class LiveTopBar extends StatefulWidget {
  const LiveTopBar({super.key, required this.side, required this.view, required this.onPick});
  final LiveSide side;
  final ChannelView view;
  final ValueChanged<ChannelView> onPick;
  @override
  State<LiveTopBar> createState() => _LiveTopBarState();
}

class _LiveTopBarState extends State<LiveTopBar> {
  int? _tab;

  @override
  void initState() {
    super.initState();
    // the first country picked as Live opens, as the phone's
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.view.isAll) return;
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
        for (final u in countries) _card(context, lead: _flag(u.$1!), name: _nice(u.$1!.name), n: _count(u.$2), on: _lit(u, v), tap: () => _open(u)),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [key(0, Icons.public_rounded, 'Countries'), key(1, Icons.live_tv_rounded, 'Categories'), key(2, Icons.star_rounded, 'Favorites')]),
        const SizedBox(height: 12),
        SizedBox(height: 132, child: ListView(scrollDirection: Axis.horizontal, children: cards)),
        if (pills.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(height: 38, child: ListView(scrollDirection: Axis.horizontal, children: pills)),
        ],
        const SizedBox(height: 12),
      ],
    );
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
    if (url == null) return foldMark(f);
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

  Widget _card(BuildContext context, {Widget? lead, IconData? icon, required String name, required int n, required bool on, required VoidCallback tap}) => Padding(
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
            const SizedBox(height: 6),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w700)),
            Text('$n channels', style: ts(11.5, c: Ink0.dim)),
          ]),
        ),
      ),
    ),
  );
}

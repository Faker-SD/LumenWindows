import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/data/addon_data.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import 'watch_customize.dart' show watchArrangeCard, watchArrangeSection;

// Customize Search (the owner's ask, 2026-11-10): which addons' lists come
// first in the results, say the AI one at the top, and which are left out,
// from a panel like Customize Home. Kept by addon name, type and list, so it
// holds on every device the account reaches.

const watchSearchHiddenPref = 'watch.search_hidden';
const watchSearchOrderPref = 'watch.search_order';

String watchSearchKey(String addon, AddonCatalog c) => '$addon|${c.type}|${c.id}';

List<String> _list(Store s, String pref) {
  try {
    return [for (final x in jsonDecode(s.watchPref(pref) ?? '[]') as List) '$x'];
  } on Object {
    return const [];
  }
}

List<String> watchSearchHidden(Store s) => _list(s, watchSearchHiddenPref);
List<String> watchSearchOrder(Store s) => _list(s, watchSearchOrderPref);

/// [keys] in the person's order; new ones keep their own order, after.
List<T> watchSearchSorted<T>(Store s, List<T> items, String Function(T) key) {
  final order = watchSearchOrder(s);
  final at = {for (final (i, k) in order.indexed) k: i};
  final indexed = [...items.indexed];
  indexed.sort((a, b) {
    final x = at[key(a.$2)] ?? (order.length + a.$1), y = at[key(b.$2)] ?? (order.length + b.$1);
    return x.compareTo(y);
  });
  return [for (final (_, v) in indexed) v];
}

String _kind(String type) => switch (type) {
  'movie' => 'Movies',
  'series' => 'Series',
  'anime' => 'Anime',
  'all' => 'All',
  final t => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}',
};

class _Choice {
  const _Choice(this.key, this.title, this.note);
  final String key;
  final String title;
  final String note;
}

/// The panel, on the right of Search, as Customize Home's.
class WatchSearchPanel extends StatefulWidget {
  const WatchSearchPanel({super.key, required this.onClose, required this.onChanged});
  final VoidCallback onClose;
  final VoidCallback onChanged;
  @override
  State<WatchSearchPanel> createState() => _WatchSearchPanelState();
}

class _WatchSearchPanelState extends State<WatchSearchPanel> {
  void _done() {
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    final all = watchSearchSorted(s, [
      for (final a in s.watchAddons(enabledOnly: true))
        for (final c in a.manifest.catalogs)
          if (c.searchable) _Choice(watchSearchKey(a.manifest.name, c), c.name.isEmpty ? _kind(c.type) : '${c.name} · ${_kind(c.type)}', a.manifest.name),
    ], (c) => c.key);
    final hidden = watchSearchHidden(s).toSet();
    final shown = [
      for (final c in all)
        if (!hidden.contains(c.key)) c,
    ];
    final off = [
      for (final c in all)
        if (hidden.contains(c.key)) c,
    ];

    void order(List<_Choice> o) {
      s.setWatchPref(watchSearchOrderPref, jsonEncode([for (final c in o) c.key, for (final c in off) c.key]));
      _done();
    }

    void hide(String key, bool on) {
      final now = watchSearchHidden(s).toSet();
      on ? now.add(key) : now.remove(key);
      s.setWatchPref(watchSearchHiddenPref, jsonEncode(now.toList()));
      _done();
    }

    void move(int i, int by) {
      final o = [...shown];
      o.insert((i + by).clamp(0, o.length - 1), o.removeAt(i));
      order(o);
    }

    return ClipRRect(
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3121212), Color(0xCC0D0D0D)]),
            border: Border(left: BorderSide(color: Color(0x1AFFFFFF))),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 22, 14, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Customize Search', style: wt(24, w: FontWeight.w800, spacing: -0.4)),
                            const SizedBox(height: 4),
                            Text('Drag to choose which results come first. Switch off the lists you never want.', style: wt(13, c: W0.text2)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close_rounded, color: W0.text),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverList.list(
                          children: [
                            watchArrangeSection('In results · ${shown.length}'),
                            if (all.isEmpty) Text('None of your addons can search yet.', style: wt(14, c: W0.text3)),
                          ],
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverReorderableList(
                          itemCount: shown.length,
                          proxyDecorator: (child, _, a) => Material(
                            type: MaterialType.transparency,
                            child: ScaleTransition(scale: Tween(begin: 1.0, end: 1.03).animate(a), child: child),
                          ),
                          onReorderItem: (from, to) {
                            final o = [...shown];
                            o.insert(to, o.removeAt(from));
                            order(o);
                          },
                          itemBuilder: (_, i) {
                            final c = shown[i];
                            return watchArrangeCard(
                              key: ValueKey(c.key),
                              lead: ReorderableDragStartListener(
                                index: i,
                                child: const MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.drag_indicator_rounded, size: 20, color: W0.text3),
                                  ),
                                ),
                              ),
                              title: c.title,
                              note: c.note,
                              on: true,
                              onChanged: (_) => hide(c.key, true),
                              more: PopupMenuButton<int>(
                                tooltip: 'Move ${c.title}',
                                color: W0.card,
                                icon: const Icon(Icons.more_horiz_rounded, size: 20, color: W0.text3),
                                onSelected: (by) => move(i, by),
                                itemBuilder: (_) => [
                                  if (i > 0)
                                    PopupMenuItem(
                                      value: -i,
                                      child: Text('Move to the top', style: wt(14)),
                                    ),
                                  if (i > 0) PopupMenuItem(value: -1, child: Text('Move up', style: wt(14))),
                                  if (i < shown.length - 1) PopupMenuItem(value: 1, child: Text('Move down', style: wt(14))),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (off.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                          sliver: SliverList.list(
                            children: [
                              watchArrangeSection(
                                'Hidden · ${off.length}',
                                end: TextButton(
                                  onPressed: () {
                                    s.setWatchPref(watchSearchHiddenPref, '[]');
                                    _done();
                                  },
                                  child: Text(
                                    'Show all',
                                    style: wt(13, w: FontWeight.w700, c: W0.text2),
                                  ),
                                ),
                              ),
                              for (final c in off)
                                watchArrangeCard(
                                  key: ValueKey('hidden ${c.key}'),
                                  lead: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.visibility_off_rounded, size: 18, color: W0.text3),
                                  ),
                                  title: c.title,
                                  note: c.note,
                                  on: false,
                                  onChanged: (_) => hide(c.key, false),
                                ),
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
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/brain/sagas.dart';
import '../../core/data/saga_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_sagas.dart';

/// Every saga, by kind, those begun first, and found by its name or a title of its.
class WatchAllSagas extends StatefulWidget {
  const WatchAllSagas({super.key});
  @override
  State<WatchAllSagas> createState() => _WatchAllSagasState();
}

class _WatchAllSagasState extends State<WatchAllSagas> {
  static const _on = 'Started';
  String? group;
  final _find = TextEditingController();

  @override
  void initState() {
    super.initState();
    final store = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(WatchSagas.i.begun(store));
    });
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([WatchSagas.i, _find]),
    builder: (context, _) {
      final store = context.store, side = W0.side(context);
      final all = WatchSagas.i.all, watched = store.sagaWatched();
      final count = {for (final s in all) s.id: store.sagaCount(s, watched)};
      final on = [
        for (final s in all)
          if (count[s.id]! case (final n, final of) when n > 0 && n < of) s,
      ];
      final groups = [if (on.isNotEmpty) _on, ...sagaGroups(all)];
      final at = groups.contains(group) ? group : groups.firstOrNull;
      final q = _find.text.trim().toLowerCase();
      final l = q.isNotEmpty
          ? [
              for (final s in all)
                if (s.name.toLowerCase().contains(q) || s.titles.any((t) => t.name.toLowerCase().contains(q))) s,
            ]
          : at == _on
          ? on
          : [
              for (final s in all)
                if (s.group == at) s,
            ];
      return LayoutBuilder(
        builder: (context, box) {
          const gap = 16.0;
          final room = box.maxWidth - side * 2;
          final n = ((room + gap) / ((isTv ? 220 : 300) + gap)).ceil().clamp(1, 9);
          final w = (room - gap * (n - 1)) / n, h = w * 9 / 16;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top, side, 24),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sagas', style: wt(isTv ? 28 : 32, w: FontWeight.w800)),
                      const SizedBox(height: 18),
                      if (!isTv) ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: TextField(
                            controller: _find,
                            style: wt(15),
                            decoration: InputDecoration(
                              hintText: 'Find a saga or a title',
                              hintStyle: wt(15, c: W0.text3),
                              prefixIcon: const Icon(Icons.search_rounded, color: W0.text2),
                              suffixIcon: q.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close_rounded, color: W0.text2), onPressed: _find.clear),
                              filled: true,
                              fillColor: W0.raised,
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (q.isEmpty)
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final g in groups)
                              if (g == at)
                                TvStart(child: WPill(g, on: true, onTap: () {}))
                              else
                                WPill(g, key: ValueKey('sagas $g'), onTap: () => setState(() => group = g)),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              if (l.isEmpty && q.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  sliver: SliverToBoxAdapter(child: Text('No saga with that name', style: wt(16, c: W0.text2))),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 56),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n, crossAxisSpacing: gap, mainAxisSpacing: gap, mainAxisExtent: h),
                    delegate: SliverChildBuilderDelegate((_, i) => WatchSagaCard(l[i], w, h, count[l[i].id]!), childCount: l.length),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}

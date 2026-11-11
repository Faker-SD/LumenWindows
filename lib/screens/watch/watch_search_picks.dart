import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_picks.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/watch_picks_data.dart';
import '../../ui/art.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_home_rows.dart' show WatchPoster, watchPosterSize;

// Room above and below a shelf's posters for their growth and focus ring.
const _lift = 10.0;

// Room for a name and year under each poster.
const _nameRoom = 48.0;

/// A titled row of posters on Search: picks before typing, results after.
/// While [loading] with nothing yet it holds grey cards; a [problem] shows as
/// one quiet line instead.
class WatchShelf extends StatelessWidget {
  const WatchShelf({super.key, required this.title, required this.items, required this.onOpen, this.note, this.loading = false, this.problem, this.onSeeAll});
  final String title;

  /// Quieter words after the title, such as the addon's name.
  final String? note;
  final List<MetaPreview> items;
  final ValueChanged<MetaPreview> onOpen;
  final bool loading;
  final String? problem;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final side = W0.side(context);
    final size = watchPosterSize(context);
    final tall = size.height + _lift * 2 + _nameRoom;
    final Widget body;
    if (problem != null) {
      body = Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Text(problem!, style: wt(15, c: W0.text2)),
      );
    } else if (loading && items.isEmpty) {
      body = SizedBox(
        height: tall,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: side, vertical: _lift),
          itemCount: 6,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, _) => Align(
            alignment: Alignment.topCenter,
            child: Container(
              width: size.width,
              height: size.height,
              decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(wlook(context).posterRadius)),
            ),
          ),
        ),
      );
    } else {
      body = SizedBox(
        height: tall,
        child: Strip0.list(
          wheel: false,
          arrowsAt: _lift + size.height / 2,
          builder: (c) => ListView.separated(
            controller: c,
            scrollDirection: Axis.horizontal,
            clipBehavior: tvClip,
            padding: EdgeInsets.symmetric(horizontal: side, vertical: _lift),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => KeyedSubtree(
              key: ValueKey('watch poster ${items[i].id}'),
              child: WatchPoster(items[i], size: size, named: true, onTap: () => onOpen(items[i])),
            ),
          ),
        ),
      );
    }
    final see = onSeeAll;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: wt(isTv ? 18 : 21, w: FontWeight.w700),
                  ),
                ),
                if (note != null) ...[const SizedBox(width: 10), Text(note!, maxLines: 1, style: wt(14, c: W0.text3))],
                if (see != null) ...[const SizedBox(width: 12), WRound(Icons.chevron_right_rounded, tip: 'See all $title', size: isTv ? 30 : 36, onTap: see)],
              ],
            ),
          ),
          SizedBox(height: problem != null ? 8 : 12 - _lift),
          body,
        ],
      ),
    );
  }
}

/// What Search shows before anything is typed: recent searches, then picks
/// worked out from what this profile watched and saved, then what is trending.
/// Each part shows only when it has something in it. Genres are the Genre
/// menu's, at the top of the page.
class WatchSearchIdle extends StatefulWidget {
  const WatchSearchIdle({super.key, required this.recent, required this.onRecent, required this.onForget, required this.onOpen});

  /// The last searches, newest first.
  final List<String> recent;
  final ValueChanged<String> onRecent;
  final VoidCallback onForget;
  final ValueChanged<MetaPreview> onOpen;
  @override
  State<WatchSearchIdle> createState() => _WatchSearchIdleState();
}

class _WatchSearchIdleState extends State<WatchSearchIdle> {
  WatchPicks _picks = WatchPicks.none;
  WatchRow? _trending;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  // Read from what is kept, so nothing waits on an addon.
  Future<void> _load() async {
    final kept = await context.storeOnce.watchPickInput(searches: widget.recent);
    final picks = await buildPicksSoon(kept.input);
    if (!mounted) return;
    setState(() {
      _picks = picks;
      _trending = trendingRow(kept.rows);
    });
  }

  Widget _pad(Widget child) => Padding(
    padding: EdgeInsets.symmetric(horizontal: W0.side(context)),
    child: child,
  );

  Widget _head(String text, {Widget? end}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: wt(isTv ? 18 : 21, w: FontWeight.w700)),
        ),
        ?end,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = _picks;
    final trending = _trending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.recent.isNotEmpty)
          _pad(
            Padding(
              padding: const EdgeInsets.only(bottom: 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _head(
                    'Recent searches',
                    end: WPill('Clear', icon: Icons.close_rounded, onTap: widget.onForget),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [for (final w in widget.recent) WPill(w, icon: Icons.history_rounded, onTap: () => widget.onRecent(w))],
                  ),
                ],
              ),
            ),
          ),
        if (p.top.isNotEmpty) WatchShelf(key: const ValueKey('watch shelf top'), title: p.personal ? 'Top picks for you' : 'Popular picks', items: p.top, onOpen: widget.onOpen),
        for (final b in p.because) WatchShelf(key: ValueKey('watch shelf because ${b.seed.id}'), title: '${b.saved ? 'Because you saved' : 'Because you watched'} ${b.seed.name}', items: b.items, onOpen: widget.onOpen),
        if (trending != null)
          WatchShelf(
            key: const ValueKey('watch shelf trending'),
            title: 'Trending now',
            note: trending.addonName,
            items: trending.items,
            onOpen: widget.onOpen,
            onSeeAll: () => context.push('/watch/all/${trending.addonId}/${Uri.encodeComponent(trending.catalog.type)}/${Uri.encodeComponent(trending.catalog.id)}'),
          ),
      ],
    );
  }
}

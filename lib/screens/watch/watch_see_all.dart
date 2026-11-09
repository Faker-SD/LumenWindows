import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_filter.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_grid.dart';
import 'watch_hover.dart';
import 'watch_stream_rows.dart' show WatchChip;

/// Movies & Shows: every title in one addon list, as a grid of posters with
/// names and years. It paints what was kept first, asks for more with the
/// list's `skip` well before the end, and offers the list's genres as chips.
class WatchSeeAll extends StatefulWidget {
  const WatchSeeAll({super.key, required this.addonId, required this.type, required this.catalog, this.genre});
  final int addonId;
  final String type;
  final String catalog;
  final String? genre;
  @override
  State<WatchSeeAll> createState() => _WatchSeeAllState();
}

class _WatchSeeAllState extends State<WatchSeeAll> {
  WatchRow? _row;
  String? _genre;
  WatchGridFeed? _feed;
  final _scroll = ScrollController();
  final _back = FocusNode(debugLabel: 'watch all back');
  final _first = FocusNode(debugLabel: 'watch all first poster');
  bool _entered = false;

  CatalogExtra? get _genres => _row?.catalog.extra.where((e) => e.name == 'genre' && e.options.isNotEmpty).firstOrNull;
  bool get _paged => _row?.catalog.extra.any((e) => e.name == 'skip') ?? false;

  @override
  void initState() {
    super.initState();
    final s = context.storeOnce;
    for (final a in s.watchAddons(enabledOnly: true)) {
      if (a.id != widget.addonId) continue;
      final c = a.manifest.catalogs.where((c) => c.type == widget.type && c.id == widget.catalog).firstOrNull;
      if (c != null) _row = WatchRow(addonId: a.id, addonName: a.manifest.name, catalog: c);
    }
    final g = _genres;
    // A list that needs a genre starts on its first one.
    _genre = g != null && g.options.contains(widget.genre) ? widget.genre : (g != null && g.isRequired ? g.options.first : null);
    _read();
  }

  // A new feed for the list as narrowed now. The grid asks for its first page.
  void _read() {
    _feed?.removeListener(_landed);
    _feed?.dispose();
    final r = _row;
    _feed = r == null
        ? null
        : (WatchGridFeed(context.storeOnce, [WatchGridSource(addonId: r.addonId, type: r.catalog.type, catalog: r.catalog.id, genre: _genre, paged: _paged)])..addListener(_landed));
  }

  @override
  void dispose() {
    _feed?.removeListener(_landed);
    _feed?.dispose();
    _scroll.dispose();
    _back.dispose();
    _first.dispose();
    super.dispose();
  }

  void _landed() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _enter();
  });

  // A TV starts on the first poster once there is one, unless focus moved on.
  void _enter() {
    if (!isTv || _entered || _first.context == null) return;
    _entered = true;
    final f = FocusManager.instance.primaryFocus;
    if (f == null || f == _back || f is FocusScopeNode || f.context == null) _first.requestFocus();
  }

  void _pick(String? genre) {
    if (genre == _genre) return;
    setState(() {
      _genre = genre;
      _read();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/watch');

  void _open(MetaPreview m) => context.push('/watch/title/${Uri.encodeComponent(m.type)}/${Uri.encodeComponent(m.id)}');

  @override
  Widget build(BuildContext context) {
    final top = isTv ? tvSafe.top + 8 : W0.top;
    final side = isTv ? 24.0 : W0.side(context);
    final r = _row;
    final genres = _genres;
    final feed = _feed;
    final head = Padding(
      padding: EdgeInsets.fromLTRB(side, top, side, 18),
      child: Row(
        children: [
          WRound(Icons.arrow_back_rounded, tip: 'Back', size: 48, focusNode: _back, onTap: _leave),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r?.title ?? 'This list',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(isTv ? 26 : 30, w: FontWeight.w800, spacing: -0.6),
                ),
                if (r != null)
                  Text(
                    r.addonName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: wt(14, c: W0.text3),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    // Posters open their hover cards over the page.
    return WatchHoverHost(
      onOpen: _open,
      child: CustomScrollView(
        controller: _scroll,
        clipBehavior: tvClip,
        slivers: [
          SliverToBoxAdapter(child: head),
          if (genres != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!genres.isRequired) WatchChip('All', on: _genre == null, onTap: () => _pick(null)),
                    for (final g in genres.options) WatchChip(g, on: _genre == g, onTap: () => _pick(g)),
                  ],
                ),
              ),
            ),
          if (feed == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Text('This list is gone. Its addon may have been removed or switched off.', style: wt(16, c: W0.text2, height: 1.45)),
              ),
            )
          else
            WatchGridSliver(feed: feed, side: side, firstNode: _first, onOpen: _open),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/brain/shelf.dart';
import '../../core/data/shelf_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_keys.dart' show watchDownloadsPath;
import 'watch_hero.dart' show watchArt;
import 'watch_home_rows.dart' show watchPosterSize;
import 'watch_next.dart';

enum _Kind { all, movies, series }

enum _Sort { added, name, year }

String _sortName(_Sort s) => switch (s) {
  _Sort.added => 'Most recent',
  _Sort.name => 'Name',
  _Sort.year => 'Year',
};

/// The first year in an addon's "2026-" or "2024-2026", or null.
int? _year(String? info) => int.tryParse(RegExp(r'\d{4}').firstMatch(info ?? '')?[0] ?? '');

const shelfIcons = {
  Shelf.watching: Icons.play_circle_rounded,
  Shelf.plan: Icons.bookmark_rounded,
  Shelf.hold: Icons.pause_circle_rounded,
  Shelf.completed: Icons.check_circle_rounded,
  Shelf.dropped: Icons.cancel_rounded,
};

/// The Library's lists under [at], to move [m] to another.
Future<void> shelfMenu(BuildContext at, MetaPreview m) async {
  final store = at.storeOnce;
  final now = store.shelf().where((t) => t.meta.id == m.id).firstOrNull;
  final to = await showMenuBelow<String>(at, [
    for (final s in Shelf.values) CheckedPopupMenuItem(value: s.name, checked: s == now?.shelf, child: Text(s.label)),
    if (now != null) ...[
      const PopupMenuDivider(),
      if (now.byHand) const PopupMenuItem(value: '', child: Text('Let it sort itself')),
      const PopupMenuItem(value: ShelfMark.off, child: Text('Take out of the Library')),
    ],
  ]);
  if (to == null || (to == now?.shelf.name && now!.byHand)) return;
  store.putOnShelf(now?.meta ?? m, to);
}

/// [saved] filtered to [kind] and put in [sort] order. It comes the last touched first.
List<ShelfTitle> _arrange(List<ShelfTitle> saved, _Kind kind, _Sort sort) {
  final out = [
    for (final m in saved)
      if (kind == _Kind.all || (kind == _Kind.movies) == (m.meta.type == 'movie')) m,
  ];
  switch (sort) {
    case _Sort.added:
      break;
    case _Sort.name:
      out.sort((a, b) => a.meta.name.toLowerCase().compareTo(b.meta.name.toLowerCase()));
    case _Sort.year:
      // Newest first; a title with no year goes last.
      out.sort((a, b) => (_year(b.meta.releaseInfo) ?? -1).compareTo(_year(a.meta.releaseInfo) ?? -1));
  }
  return out;
}

/// Movies & Shows' Library: everything of this profile's on its list, each title moved by itself as it's watched, or by
/// hand from its three dots or a right-click. A poster opens its title page.
class WatchLibrary extends StatefulWidget {
  const WatchLibrary({super.key});
  @override
  State<WatchLibrary> createState() => _WatchLibraryState();
}

class _WatchLibraryState extends State<WatchLibrary> {
  // null: all of them
  Shelf? _shelf = Shelf.watching;
  var _chosen = false;
  var _kind = _Kind.all;
  var _sort = _Sort.added;
  late final _tabNodes = {for (final t in [null, ...Shelf.values]) t: FocusNode(debugLabel: 'watch library tab ${t?.name ?? 'all'}')};

  @override
  void initState() {
    super.initState();
    // which shows were seen to their end, read a few at a time
    final store = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(store.settleAll(stop: () => !mounted));
    });
  }

  @override
  void dispose() {
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _pickSort(BuildContext at) async {
    final s = await showMenuBelow<_Sort>(at, [for (final s in _Sort.values) PopupMenuItem(value: s, child: Text(_sortName(s)))]);
    if (s != null && mounted) setState(() => _sort = s);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final side = W0.side(context);
    final every = _arrange(store.shelf(), _kind, _sort);
    // it opens on what's being watched, or on all of it when nothing is
    if (!_chosen && !every.any((t) => t.shelf == _shelf)) _shelf = null;
    final items = _shelf == null ? every : [for (final t in every) if (t.shelf == _shelf) t];
    final empty = switch (_shelf) {
      null => switch (_kind) {
        _Kind.all => ('Nothing here yet', "What you save with the bookmark on a title's page, or start watching, shows here on its list."),
        _Kind.movies => ('No movies here', 'Movies you save or watch show up here.'),
        _Kind.series => ('No series here', 'Series you save or watch show up here.'),
      },
      Shelf.watching => ('Nothing in progress', 'Start a film or an episode and it waits here for you.'),
      Shelf.plan => ('Nothing planned', "The bookmark on a title's page puts it here."),
      Shelf.hold => ('Nothing on hold', "For what you'll come back to: the three dots on a title move it here."),
      Shelf.completed => ('Nothing finished yet', 'Films you finish come here by themselves, and series when you see their last episode.'),
      Shelf.dropped => ('Nothing dropped', "For what you won't go on with: the three dots on a title move it here."),
    };
    return LayoutBuilder(
      builder: (context, box) {
        final size = watchPosterSize(context);
        const gap = 18.0;
        final cols = math.max(1, ((box.maxWidth - side * 2 + gap) / (size.width + gap)).floor());
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top, side, 24),
              sliver: SliverToBoxAdapter(child: _head(every)),
            ),
            if (items.isEmpty)
              SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: SliverToBoxAdapter(child: _Empty(empty.$1, empty.$2)))
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 56),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: gap, mainAxisSpacing: 22, mainAxisExtent: size.height + (wlook(context).names ? 52 : 12)),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => Align(alignment: Alignment.topLeft, child: _Poster(items[i], size: size, all: _shelf == null, key: ValueKey(items[i].meta.id))),
                    childCount: items.length,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _head(List<ShelfTitle> every) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Library', style: wt(isTv ? 28 : 32, w: FontWeight.w800)),
      const SizedBox(height: 18),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final t in [null, ...Shelf.values])
            if (t == _shelf)
              TvStart(child: _tabPill(t, every))
            else
              _tabPill(t, every),
          if (!isTv) WPill('Downloads', icon: Icons.download_rounded, onTap: () => context.go(watchDownloadsPath)),
        ],
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final k in _Kind.values)
            _Chip(
              switch (k) {
                _Kind.all => 'Movies and series',
                _Kind.movies => 'Movies',
                _Kind.series => 'Series',
              },
              on: _kind == k,
              onTap: () => setState(() => _kind = k),
            ),
          const SizedBox(width: 8),
          Builder(builder: (at) => WPill(_sortName(_sort), icon: Icons.sort_rounded, onTap: () => _pickSort(at))),
        ],
      ),
    ],
  );

  Widget _tabPill(Shelf? t, List<ShelfTitle> every) {
    final n = t == null ? every.length : every.where((x) => x.shelf == t).length;
    return WPill(
      [t?.label ?? 'All', if (n > 0) '$n'].join('  '),
      key: ValueKey('library list ${t?.name ?? 'all'}'),
      icon: t == null ? null : shelfIcons[t],
      on: _shelf == t,
      focusNode: _tabNodes[t],
      onTap: () => setState(() {
        _shelf = t;
        _chosen = true;
      }),
    );
  }
}

/// A filter: the picked one is outlined, so it reads apart from the tabs.
class _Chip extends StatelessWidget {
  const _Chip(this.label, {required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => WFocus(
    onTap: onTap,
    radius: 999,
    grow: 1.03,
    builder: (_, lit) => AnimatedContainer(
      duration: motion(context, W0.focus),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: lit ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: on ? W0.text : Colors.transparent, width: 1.5),
      ),
      child: Text(label, style: wt(14.5, w: FontWeight.w600, c: on ? W0.text : W0.text2)),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.title, this.line);
  final String title;
  final String line;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Text(title, style: wt(20, w: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(line, style: wt(15, c: W0.text2)),
    ],
  );
}

/// A 2:3 poster in the profile's size, with its name and line under it when
/// the profile shows names, and a bar for how far it got.
class _Poster extends StatefulWidget {
  const _Poster(this.t, {super.key, required this.size, required this.all});
  final ShelfTitle t;
  final Size size;

  /// Among all the lists: which one it's on is said on it.
  final bool all;
  @override
  State<_Poster> createState() => _PosterState();
}

class _PosterState extends State<_Poster> {
  late final _node = FocusNode(debugLabel: 'watch library poster ${widget.t.meta.id}');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _open() => context.push('/watch/title/${Uri.encodeComponent(widget.t.meta.type)}/${Uri.encodeComponent(widget.t.meta.id)}');

  @override
  Widget build(BuildContext context) {
    final m = widget.t.meta, shelf = widget.t.shelf, w = widget.t.place;
    final part = w != null && shelf == Shelf.watching && !w.upNext && !w.done;
    final line = shelf != Shelf.watching || w == null
        ? (m.releaseInfo ?? (shelf == Shelf.completed && m.type != 'movie' ? w?.label : null) ?? (m.type == 'movie' ? 'Movie' : 'Series'))
        : part
        ? [?w.label, leftText(w.left)].join(' · ')
        : w.upNext
        ? (w.label == null ? 'Next episode' : '${w.label} next')
        : 'Up to date';
    final size = widget.size;
    final url = webArt(watchArt(m.poster));
    final gap = WArtGap(m.name);
    final names = wlook(context).names;
    final radius = BorderRadius.circular(wlook(context).posterRadius);
    return SizedBox(
      width: size.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Builder(
            builder: (at) => TvMenu(
              onMenu: () => shelfMenu(at, m),
              child: GestureDetector(
                onSecondaryTap: () => shelfMenu(at, m),
                child: Stack(
                  children: [
                  Semantics(
                    label: m.name,
                    button: true,
                    excludeSemantics: true,
                    child: WFocus(
                      focusNode: _node,
                      onTap: _open,
                      grow: isTv ? 1 : 1.06,
                      radius: wlook(context).posterRadius,
                      builder: (_, _) => ClipRRect(
                        borderRadius: radius,
                        child: SizedBox.fromSize(
                          size: size,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (url == null) gap else NetImage(url, failed: gap, cacheWidth: (size.width * MediaQuery.devicePixelRatioOf(context)).round()),
                              if (part && w.fraction > 0)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  height: 4,
                                  child: ColoredBox(
                                    color: const Color(0x33FFFFFF),
                                    child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: w.fraction, child: ColoredBox(color: progressTint(context))),
                                  ),
                                ),
                              if (widget.all) Positioned(left: 7, top: 7, child: _dot(Icon(shelfIcons[shelf], size: 15, color: shelf == Shelf.completed ? const Color(0xFF34C759) : W0.text))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                    if (!isTv)
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Builder(
                          builder: (dots) => Semantics(
                            button: true,
                            label: 'Move ${m.name}',
                            excludeSemantics: true,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                key: ValueKey('library move ${m.id}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => shelfMenu(dots, m),
                                child: Padding(padding: const EdgeInsets.fromLTRB(12, 7, 7, 12), child: _dot(const Icon(Icons.more_horiz_rounded, size: 17))),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (names) ...[
            const SizedBox(height: 7),
            // The name opens it too, for a mouse. The poster already says it to a screen reader.
            ExcludeSemantics(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: _open,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(14, w: FontWeight.w600)),
                      if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, c: W0.text3)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Widget _dot(Widget child) => Container(
  padding: const EdgeInsets.all(4),
  decoration: const BoxDecoration(color: Color(0xB3000000), shape: BoxShape.circle),
  child: child,
);

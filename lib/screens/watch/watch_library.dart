import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/data/watch_library_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_keys.dart' show watchDownloadsPath;
import 'watch_hero.dart' show watchArt;
import 'watch_home_rows.dart' show watchPosterSize;
import 'watch_next.dart';

enum _Tab { saved, watching, watched }

enum _Kind { all, movies, series }

enum _Sort { added, name, year }

String _tabName(_Tab t) => switch (t) {
  _Tab.saved => 'Saved',
  _Tab.watching => 'Watching',
  _Tab.watched => 'Watched',
};

String _sortName(_Sort s) => switch (s) {
  _Sort.added => 'Recently added',
  _Sort.name => 'Name',
  _Sort.year => 'Year',
};

/// The first year in an addon's "2026-" or "2024-2026", or null.
int? _year(String? info) => int.tryParse(RegExp(r'\d{4}').firstMatch(info ?? '')?[0] ?? '');

/// [saved] filtered to [kind] and put in [sort] order. Saved comes newest first.
List<MetaPreview> _arrange(List<MetaPreview> saved, _Kind kind, _Sort sort) {
  final out = [
    for (final m in saved)
      if (kind == _Kind.all || (kind == _Kind.movies) == (m.type == 'movie')) m,
  ];
  switch (sort) {
    case _Sort.added:
      break;
    case _Sort.name:
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    case _Sort.year:
      // Newest first; a title with no year goes last.
      out.sort((a, b) => (_year(b.releaseInfo) ?? -1).compareTo(_year(a.releaseInfo) ?? -1));
  }
  return out;
}

/// One poster of the Library's grids: what it shows and where it goes.
class _Item {
  const _Item({required this.type, required this.id, required this.name, this.poster, this.line, this.fraction});
  final String type;
  final String id;
  final String name;
  final String? poster;

  /// The year, or the episode and how much is left.
  final String? line;

  /// How far it got, for Watching.
  final double? fraction;
}

/// Movies & Shows: what this profile saved, what it is part way through, and
/// what it has watched, each as a poster grid. A poster opens its title page.
class WatchLibrary extends StatefulWidget {
  const WatchLibrary({super.key});
  @override
  State<WatchLibrary> createState() => _WatchLibraryState();
}

class _WatchLibraryState extends State<WatchLibrary> {
  var _tab = _Tab.saved;
  var _kind = _Kind.all;
  var _sort = _Sort.added;
  late final _tabNodes = {for (final t in _Tab.values) t: FocusNode(debugLabel: 'watch library tab ${t.name}')};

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
    final (items, empty) = switch (_tab) {
      _Tab.saved => (
        [for (final m in _arrange(store.watchLibrary(), _kind, _sort)) _Item(type: m.type, id: m.id, name: m.name, poster: m.poster, line: m.releaseInfo)],
        switch (_kind) {
          _Kind.all => ('Nothing saved yet', "Press the bookmark on a title's page to save it here."),
          _Kind.movies => ('No movies saved', 'Movies you save show up here.'),
          _Kind.series => ('No series saved', 'Series you save show up here.'),
        },
      ),
      _Tab.watching => (
        [
          for (final w in store.continueWatching(limit: 60))
            _Item(type: w.type, id: w.id, name: w.name, poster: w.poster, line: w.upNext ? (w.label == null ? 'Next episode' : '${w.label} next') : [?w.label, leftText(w.left)].join(' · '), fraction: w.upNext ? null : w.fraction),
        ],
        ('Nothing in progress', 'Start a film or an episode and it waits here for you.'),
      ),
      _Tab.watched => (
        [for (final w in store.watchHistory()) _Item(type: w.type, id: w.id, name: w.name, poster: w.poster, line: w.label)],
        ('Nothing watched yet', 'Films and episodes you finish, or mark watched, show up here.'),
      ),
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
              sliver: SliverToBoxAdapter(child: _head()),
            ),
            if (items.isEmpty)
              SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: SliverToBoxAdapter(child: _Empty(empty.$1, empty.$2)))
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 56),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: gap, mainAxisSpacing: 22, mainAxisExtent: size.height + (wlook(context).names ? 52 : 12)),
                  delegate: SliverChildBuilderDelegate((_, i) => Align(alignment: Alignment.topLeft, child: _Poster(items[i], size: size)), childCount: items.length),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _head() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Library', style: wt(isTv ? 28 : 32, w: FontWeight.w800)),
      const SizedBox(height: 18),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final t in _Tab.values)
            if (t == _Tab.saved)
              TvStart(child: _tabPill(t))
            else
              _tabPill(t),
          if (!isTv) WPill('Downloads', icon: Icons.download_rounded, onTap: () => context.go(watchDownloadsPath)),
        ],
      ),
      if (_tab == _Tab.saved) ...[
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final k in _Kind.values)
              _Chip(
                switch (k) {
                  _Kind.all => 'All',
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
    ],
  );

  Widget _tabPill(_Tab t) => WPill(_tabName(t), on: _tab == t, focusNode: _tabNodes[t], onTap: () => setState(() => _tab = t));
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
  const _Poster(this.item, {required this.size});
  final _Item item;
  final Size size;
  @override
  State<_Poster> createState() => _PosterState();
}

class _PosterState extends State<_Poster> {
  late final _node = FocusNode(debugLabel: 'watch library poster ${widget.item.id}');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _open() => context.push('/watch/title/${Uri.encodeComponent(widget.item.type)}/${Uri.encodeComponent(widget.item.id)}');

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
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
          Semantics(
            label: m.name,
            button: true,
            excludeSemantics: true,
            child: WFocus(
              focusNode: _node,
              onTap: _open,
              grow: isTv ? 1 : 1.045,
              radius: wlook(context).posterRadius,
              builder: (_, _) => ClipRRect(
                borderRadius: radius,
                child: SizedBox.fromSize(
                  size: size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (url == null) gap else NetImage(url, failed: gap, cacheWidth: (size.width * MediaQuery.devicePixelRatioOf(context)).round()),
                      if (m.fraction case final f? when f > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 4,
                          child: ColoredBox(
                            color: const Color(0x33FFFFFF),
                            child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: f, child: ColoredBox(color: progressTint(context))),
                          ),
                        ),
                    ],
                  ),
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
                      if (m.line case final line? when line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, c: W0.text3)),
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

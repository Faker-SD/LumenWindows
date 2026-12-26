import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_collections.dart';
import '../../core/data/addon_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/strip.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_grid.dart';
import 'watch_hero.dart' show watchArt;
import 'watch_hover.dart';
import 'watch_start_note.dart';

// Collections on Home: a row of big cards for each, and a page of titles for
// each card. See core/addons/watch_collections.dart.

/// A card's size: wide cards as Home's banner cards, tall ones as posters.
Size watchFolderSize(BuildContext context, FolderShape shape) {
  final scale = wlook(context).posters.scale * (isTv ? 0.85 : 1);
  return switch (shape) {
    // as big as Continue watching's wide cards on a PC, so the rows sit as one (the owner, 2026-12-02)
    FolderShape.landscape => isTv ? Size(220 * scale, 124 * scale) : const Size(320, 180),
    FolderShape.poster => Size(150 * scale, 225 * scale),
    FolderShape.square => Size(160 * scale, 160 * scale),
  };
}

String watchFolderPath(WatchCollection c, CollectionFolder f) => '/watch/collection/${Uri.encodeComponent(c.id)}/${Uri.encodeComponent(f.id)}';

/// One collection: its name, then its folders as cards.
class WatchCollectionRow extends StatelessWidget {
  const WatchCollectionRow({super.key, required this.collection, required this.side});
  final WatchCollection collection;
  final double side;

  @override
  Widget build(BuildContext context) {
    // Only folders whose lists are here: an addon this device lacks leaves them out.
    final s = context.storeOnce;
    final c = WatchCollection(
      id: collection.id,
      title: collection.title,
      backdrop: collection.backdrop,
      folders: [
        for (final f in collection.folders)
          if (f.sources.isEmpty || s.folderSources(f).isNotEmpty) f,
      ],
    );
    if (c.folders.isEmpty) {
      // Its lists come through Vesper Catalog, which needs a TMDB key: say so, not hide it (the owner, 2026-12-02)
      final tmdb = collection.folders.any((f) => f.sources.any((x) => x.addon == 'vesper.catalog'));
      // the starting ones (Discover, Platform Streaming, Genres) left out until there's a key: someone new sees
      // Movies plain, with the catalog's rows, not three notes (the owner, 2026-12-21)
      if (!tmdb) return const SizedBox.shrink();
      // but one card for all four, until it's sent away (the owner, 2026-12-26)
      if (defaultCollections.any((d) => d.id == collection.id)) return collection.id == defaultCollections.first.id ? WatchStartNote(side: side) : const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(collection.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(isTv ? 18 : 21, w: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('These folders show titles from TMDB, so they need your TMDB key. Add it in Settings, Integrations.', style: wt(15, c: W0.text2)),
            const SizedBox(height: 10),
            WPill('Add the TMDB key', icon: Icons.key_rounded, onTap: () => context.go('/watch/settings')),
          ],
        ),
      );
    }
    final tall = c.folders.map((f) => watchFolderSize(context, f.shape).height).fold(0.0, math.max);
    const lift = 10.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: Text(
            c.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: wt(isTv ? 18 : 21, w: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12 - lift),
        SizedBox(
          height: tall + lift * 2,
          child: Strip0.list(
            wheel: false,
            arrowsAt: lift + tall / 2,
            builder: (s) => ListView.separated(
              controller: s,
              scrollDirection: Axis.horizontal,
              clipBehavior: tvClip,
              padding: EdgeInsets.symmetric(horizontal: side, vertical: lift),
              itemCount: c.folders.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => Align(
                alignment: Alignment.topCenter,
                child: WatchFolderCard(folder: c.folders[i], onTap: () => context.push(watchFolderPath(c, c.folders[i]))),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// A folder's first titles, asked once a run, for cards drawn from them.
final _firstTitles = <String, Future<List<MetaPreview>>>{};

Future<List<MetaPreview>> _firstOf(BuildContext context, CollectionFolder f) {
  final s = context.storeOnce;
  final sources = s.folderSources(f);
  if (sources.isEmpty) return Future.value(const []);
  final src = sources.first;
  return _firstTitles.putIfAbsent(src.key, () => s.watchFetch(src.addonId, src.path(0), parseMetas).then((v) => v ?? const <MetaPreview>[], onError: (Object _) => const <MetaPreview>[]));
}

Color? _hex(String? s) {
  final v = int.tryParse((s ?? '').replaceFirst('#', ''), radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// One folder's card. Its own picture, else its color with its name, else
/// art from its first titles: a wide picture, or a fan of posters.
class WatchFolderCard extends StatefulWidget {
  const WatchFolderCard({super.key, required this.folder, required this.onTap});
  final CollectionFolder folder;
  final VoidCallback onTap;
  @override
  State<WatchFolderCard> createState() => _WatchFolderCardState();
}

class _WatchFolderCardState extends State<WatchFolderCard> {
  bool _over = false;
  int _hovers = 0;

  Widget _name(double size, {Color color = Colors.white, bool always = false}) {
    final f = widget.folder;
    if (f.hideName && !f.drawn && !always) return const SizedBox.shrink();
    return Text(
      [?f.emoji, f.title].join(' '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: wt(size, w: FontWeight.w800, c: color, spacing: -0.4, height: 1.05).copyWith(shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 14)]),
    );
  }

  Widget _art(Size size) {
    final f = widget.folder;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cache = (size.width * dpr).round();
    // The GIF plays while the pointer is over the card, or focus rests on it.
    // only a real GIF: a still picture put there (the decades' have none of their number) would wipe the card's own
    // (a .gifv or .webp moves too: the owner's streaming folders' are .gifv, 2026-12-22)
    final moving = f.gif != null && RegExp(r'\.(gif|gifv|webp|apng)$').hasMatch(f.gif!.toLowerCase().split('?').first);
    final pic = _over && moving ? f.gif : (f.drawn ? null : f.cover);
    if (pic != null && pic.trim().isNotEmpty) {
      final plain = ColoredBox(color: _hex(f.color) ?? W0.raised, child: Center(child: _name(size.height * 0.2, always: true)));
      final other = [f.gif, f.logo].where((x) => x != null && x.trim().isNotEmpty && x != pic).firstOrNull;
      return Stack(
        fit: StackFit.expand,
        children: [
          NetImage(
            pic,
            fit: BoxFit.cover,
            // each time the pointer comes, the animation starts from its beginning
            cacheWidth: pic == f.gif && _over ? cache + 2 + _hovers % 500 : cache,
            // a picture that won't load: its color and its name, never a black card (the owner, 2026-12-22)
            // else its animation or its logo, when one of those still loads (the owner, 2026-12-22: covers gone at their site)
            // the animation stands still until the pointer or focus is on the card (the owner, 2026-12-22)
            // the animation: its first picture standing still, and played from its beginning while the pointer is on it
            failed: other == null
                ? plain
                : other == f.gif && _over
                ? NetImage(other, fit: BoxFit.cover, cacheWidth: cache + 2 + _hovers % 500, failed: plain)
                : NetImage(other, fit: other == f.logo ? BoxFit.contain : BoxFit.cover, cacheWidth: cache, still: other == f.gif, failed: plain),
          ),
          // the cover alone, as made: its own picture already carries the name or the decade, so no logo
          // over its middle (the owner, 2026-12-02, beside another player's cards)
          Align(
              alignment: Alignment.bottomLeft,
              child: Padding(padding: const EdgeInsets.all(12), child: _name(size.height * 0.15)),
            ),
        ],
      );
    }
    final color = _hex(f.color);
    if (color != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.white, 0.08)!, color]),
        ),
        child: Center(
          child: f.logo != null
              ? Padding(
                  padding: EdgeInsets.all(size.height * 0.18),
                  child: NetImage(f.logo!, fit: BoxFit.contain, failed: _name(size.height * 0.2)),
                )
              : Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _name(size.height * 0.2)),
        ),
      );
    }
    return FutureBuilder<List<MetaPreview>>(
      future: _firstOf(context, f),
      builder: (_, snap) {
        final items = snap.data ?? const <MetaPreview>[];
        final Widget back;
        if (f.art == FolderArt.posters) {
          final posters = [for (final m in items) ?webArt(watchArt(m.poster))].take(4).toList();
          back = Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFF15151A)),
              for (final (i, p) in posters.indexed)
                Positioned(
                  right: -size.width * 0.06 + i * size.width * 0.13,
                  top: size.height * (0.1 - i * 0.02),
                  height: size.height * 0.95,
                  width: size.height * 0.63,
                  child: Transform.rotate(
                    angle: 0.08 - i * 0.05,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: NetImage(p, fit: BoxFit.cover, cacheWidth: 200, failed: const SizedBox.shrink()),
                    ),
                  ),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [Color(0xFF15151A), Color(0xD015151A), Color(0x0015151A)], stops: [0, 0.42, 0.75]),
                ),
              ),
            ],
          );
        } else {
          final wide = [for (final m in items) ?webArt(watchArt(m.background, wide: true))].firstOrNull;
          back = Stack(
            fit: StackFit.expand,
            children: [
              if (wide != null)
                NetImage(
                  wide,
                  fit: BoxFit.cover,
                  cacheWidth: cache,
                  failed: const ColoredBox(color: W0.raised),
                )
              else
                const ColoredBox(color: W0.raised),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x10000000), Color(0xB0000000)]),
                ),
              ),
            ],
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            back,
            Align(
              alignment: f.art == FolderArt.posters ? Alignment.centerLeft : Alignment.bottomLeft,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 12, f.art == FolderArt.posters ? size.width * 0.45 : 12, 12),
                child: f.logo != null ? NetImage(f.logo!, fit: BoxFit.contain, failed: _name(size.height * 0.17)) : _name(size.height * 0.17),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = watchFolderSize(context, widget.folder.shape);
    final r = wlook(context).posterRadius;
    return MouseRegion(
      onEnter: (_) => setState(() {
        _over = true;
        _hovers++;
      }),
      onExit: (_) => setState(() => _over = false),
      child: Semantics(
        button: true,
        label: widget.folder.title,
        excludeSemantics: true,
        child: WFocus(
          onTap: widget.onTap,
          grow: isTv ? 1 : 1.05,
          radius: r,
          onFocus: (v) {
            if (!isTv) return;
            setState(() {
              if (v && !_over) _hovers++;
              _over = v;
            });
          },
          builder: (_, _) => ClipRRect(
            borderRadius: BorderRadius.circular(r),
            child: SizedBox.fromSize(size: size, child: _art(size)),
          ),
        ),
      ),
    );
  }
}

/// A folder's titles, from every list it gathers, as a grid.
class WatchFolderPage extends StatefulWidget {
  const WatchFolderPage({super.key, required this.collectionId, required this.folderId});
  final String collectionId;
  final String folderId;
  @override
  State<WatchFolderPage> createState() => _WatchFolderPageState();
}

class _WatchFolderPageState extends State<WatchFolderPage> {
  WatchCollection? _c;
  CollectionFolder? _f;
  WatchGridFeed? _feed;
  final _first = FocusNode(debugLabel: 'watch folder first poster');

  @override
  void initState() {
    super.initState();
    final s = context.storeOnce;
    _c = s.watchCollections.where((c) => c.id == widget.collectionId).firstOrNull;
    _f = _c?.folders.where((f) => f.id == widget.folderId).firstOrNull;
    final f = _f;
    if (f != null) {
      final sources = s.folderSources(f);
      if (sources.isNotEmpty) _feed = WatchGridFeed(s, sources);
    }
  }

  @override
  void dispose() {
    _feed?.dispose();
    _first.dispose();
    super.dispose();
  }

  void _open(MetaPreview m) => context.push('/watch/title/${Uri.encodeComponent(m.type)}/${Uri.encodeComponent(m.id)}');

  @override
  Widget build(BuildContext context) {
    final top = isTv ? tvSafe.top + 8 : W0.top;
    final side = isTv ? 24.0 : W0.side(context);
    final f = _f;
    final feed = _feed;
    final back = f?.background;
    return WatchHoverHost(
      onOpen: _open,
      child: Stack(
        children: [
          if (back != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 420,
              child: ShaderMask(
                shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99FFFFFF), Color(0x00FFFFFF)]).createShader(r),
                blendMode: BlendMode.dstIn,
                child: NetImage(back, fit: BoxFit.cover, failed: const SizedBox.shrink()),
              ),
            ),
          CustomScrollView(
            clipBehavior: tvClip,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, top, side, 22),
                  child: Row(
                    children: [
                      WRound(Icons.arrow_back_rounded, tip: 'Back', size: 48, onTap: () => context.canPop() ? context.pop() : context.go('/watch')),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              f?.title ?? 'This folder',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: wt(isTv ? 26 : 30, w: FontWeight.w800, spacing: -0.6),
                            ),
                            if (_c != null) Text(_c!.title, style: wt(14, c: W0.text3)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (feed == null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Text(f == null ? 'This folder is gone.' : 'None of the addons this folder reads is here or switched on. Add them in Settings, Addons.', style: wt(16, c: W0.text2, height: 1.45)),
                  ),
                )
              else
                WatchGridSliver(feed: feed, side: side, firstNode: _first, onOpen: _open),
            ],
          ),
        ],
      ),
    );
  }
}

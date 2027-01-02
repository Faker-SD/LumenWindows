import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/profile_data.dart' show ProfileData;
import '../../core/data/shelf_data.dart';
import '../../core/data/watch_library_data.dart';
import '../../ui/art.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_hero.dart';
import 'watch_hover.dart';
import 'watch_library.dart' show shelfMenu;
import 'watch_release.dart' show WatchCinemaTag;

/// Poster size: 176x264 on a PC and 150x225 on a TV at Medium, scaled by the
/// profile's Poster size.
Size watchPosterSize(BuildContext c) {
  final w = wlook(c).posterWidth(tv: isTv);
  return Size(w, (w * 1.5).roundToDouble());
}

// Room for a name under each poster, when the profile shows them.
const _nameRoom = 48.0;

// Room above and below a row's posters for their growth and focus ring.
const _lift = 10.0;

/// One row on Home: its name, then its posters sideways, or one quiet line
/// saying why it is empty.
class WatchRowView extends StatefulWidget {
  const WatchRowView({
    super.key,
    required this.row,
    required this.items,
    required this.side,
    required this.onOpen,
    this.onMore,
    this.onFocusItem,
    this.firstNode,
    this.onSeeAll,
    this.onArrange,
    this.first = false,
    this.last = false,
  });
  final WatchRow row;

  /// The row's titles with any further pages added.
  final List<MetaPreview> items;
  final double side;
  final ValueChanged<MetaPreview> onOpen;

  /// Asks for the next page. Null when the row has no more.
  final VoidCallback? onMore;
  final ValueChanged<MetaPreview>? onFocusItem;

  /// Given to the first poster, so a TV can start there.
  final FocusNode? firstNode;

  /// Opens the whole list, from the round arrow by the row's name.
  final VoidCallback? onSeeAll;

  /// Move up, Move down or Hide row, from the header's menu.
  final ValueChanged<RowMove>? onArrange;

  /// The row's place among those shown, so the menu offers only real moves.
  final bool first, last;
  @override
  State<WatchRowView> createState() => _WatchRowViewState();
}

/// What a row header's menu can do.
enum RowMove { up, down, hide }

class _WatchRowViewState extends State<WatchRowView> {
  ScrollController? _scroll;

  @override
  void dispose() {
    super.dispose();
  }

  // Right-click the header on a PC, or the menu key on its arrow on a TV.
  Future<void> _menu(BuildContext at) async {
    final arrange = widget.onArrange;
    if (arrange == null) return;
    final move = await showMenuBelow<RowMove>(at, [
      PopupMenuItem(value: RowMove.up, enabled: !widget.first, child: const Text('Move up')),
      PopupMenuItem(value: RowMove.down, enabled: !widget.last, child: const Text('Move down')),
      const PopupMenuItem(value: RowMove.hide, child: Text('Hide row')),
    ]);
    if (move != null) arrange(move);
  }

  @override
  void initState() {
    super.initState();
    _checkSoon();
  }

  @override
  void didUpdateWidget(WatchRowView old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length || (old.onMore == null) != (widget.onMore == null)) _checkSoon();
  }

  void _checkSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _check();
  });

  // Near the end, or a row too short to fill the width, asks for more.
  void _check() {
    final s = _scroll;
    if (widget.onMore == null || s == null || !s.hasClients) return;
    if (s.position.extentAfter < watchPosterSize(context).width * 4) widget.onMore!();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    // a row set to wide shows the films' backdrops, 16:9 (the owner, 2026-12-21)
    final wide = context.storeOnce.homeRowWide(row.key);
    final tall = watchPosterSize(context);
    final size = wide ? Size((tall.width * 1.9).roundToDouble(), (tall.width * 1.9 * 9 / 16).roundToDouble()) : tall;
    final Widget body;
    if (row.problem != null) {
      body = Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.side),
        child: Text(
          row.problem!,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: wt(15, c: W0.text3),
        ),
      );
    } else if (widget.items.isEmpty) {
      // Keeps the names' room too, so nothing jumps when the posters arrive.
      body = SizedBox(
        height: size.height + _lift * 2 + (wlook(context).names ? _nameRoom : 0),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: widget.side, vertical: _lift),
          itemCount: 8,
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
      final names = wlook(context).names;
      body = SizedBox(
        height: size.height + _lift * 2 + (names ? _nameRoom : 0),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (_) {
            _check();
            return false;
          },
          child: Strip0.list(
            wheel: false,
            arrowsAt: _lift + size.height / 2,
            builder: (c) {
              _scroll = c;
              final list = ListView.separated(
                controller: c,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: EdgeInsets.symmetric(horizontal: widget.side, vertical: _lift),
                itemCount: widget.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => WatchPoster(widget.items[i], size: size, wide: wide, named: names, node: i == 0 ? widget.firstNode : null, onTap: () => widget.onOpen(widget.items[i]), onFocus: widget.onFocusItem),
              );
              // a poster scrolled past the row's start goes under a black edge there, not half-shown beside the menu
              // (the owner, 2026-12-22); a TV's rows keep their own way
              return isTv ? list : ClipRect(clipper: _FromEdge(widget.side - 6), child: list);
            },
          ),
        ),
      );
    }
    final title = Text(
      row.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: wt(isTv ? 18 : 21, w: FontWeight.w700),
    );
    final see = widget.onSeeAll;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Builder(
          builder: (at) => GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTap: () => _menu(at),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.side),
              child: Row(
                children: [
                  // No round arrow beside the name any more (the owner, 2026-11-11):
                  // on a computer the name itself opens See all.
                  Flexible(child: watchSeeAllTitle(title, row.title, see)),
                ],
              ),
            ),
          ),
        ),
        SizedBox(height: row.problem != null ? 8 : 12 - _lift),
        body,
      ],
    );
  }
}

/// A row's name, which opens See all with a click on a computer. On a TV it
/// is only a name, so the remote goes from row to row without stopping on it.
Widget watchSeeAllTitle(Widget title, String name, VoidCallback? see) => see == null || isTv
    ? title
    : Semantics(
        label: 'See all $name',
        button: true,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(onTap: see, child: title),
        ),
      );

/// Opens Save to Library or Remove from Library under [at], for [m].
Future<void> posterMenu(BuildContext at, MetaPreview m) async {
  final store = at.storeOnce;
  final saved = store.inLibrary(m.type, m.id);
  final go = await showMenuBelow<String>(at, [
    PopupMenuItem(value: 'save', child: Text(saved ? 'Remove from Library' : 'Save to Library')),
    if (!store.kidsMode) const PopupMenuItem(value: 'list', child: Text('Move to a list…')),
  ]);
  if (go == 'list' && at.mounted) return shelfMenu(at, m);
  if (go != 'save') return;
  store.bookmark(m, !saved);
}

final _imdb = RegExp(r'^tt\d+$');

/// Cinemeta's poster for an IMDb title, for when a list's own fails.
String? watchSparePoster(String id) => _imdb.hasMatch(id) ? 'https://images.metahub.space/poster/medium/$id/img' : null;

/// One poster that opens its title. Right-click (a TV's long press or menu
/// key) offers Save to Library. With [named], its name and year sit under it.
class WatchPoster extends StatelessWidget {
  const WatchPoster(this.m, {super.key, required this.size, required this.onTap, this.named = false, this.wide = false, this.node, this.onFocus});
  final MetaPreview m;
  /// The film's backdrop in place of its poster, for a wide row.
  final bool wide;
  final Size size;
  final VoidCallback onTap;
  final bool named;
  final FocusNode? node;
  final ValueChanged<MetaPreview>? onFocus;

  @override
  Widget build(BuildContext context) {
    final poster = Builder(
      builder: (at) => TvMenu(
        onMenu: () => posterMenu(at, m),
        child: GestureDetector(onSecondaryTap: () => posterMenu(at, m), child: _art(at)),
      ),
    );
    if (!named) return poster;
    return SizedBox(
      width: size.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          poster,
          const SizedBox(height: 7),
          // The poster already says its name to a screen reader.
          ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(14, w: FontWeight.w600),
                ),
                if (m.releaseInfo != null) Text(m.releaseInfo!, maxLines: 1, style: wt(12, c: W0.text3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _art(BuildContext context) {
    final url = webArt(watchArt(wide && (m.background ?? '').isNotEmpty ? m.background : m.poster));
    // A poster that fails, or a list that sends none, falls back to
    // Cinemeta's poster for the same IMDb title before showing just its name.
    final spare = watchSparePoster(m.id);
    final name = WArtGap(m.name);
    final gap = spare == null || spare == url ? name : NetImage(spare, failed: name, cacheWidth: (size.width * MediaQuery.devicePixelRatioOf(context)).round());
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget out = WFocus(
      focusNode: node,
      onTap: onTap,
      // A TV rings the focused poster without growing it.
      grow: isTv ? 1 : 1.06,
      onFocus: (v) {
        if (v) onFocus?.call(m);
      },
      // drawn once and only scaled, so growing costs nothing
      builder: (_, _) => RepaintBoundary(child: ClipRRect(
        borderRadius: BorderRadius.circular(wlook(context).posterRadius),
        child: SizedBox.fromSize(
          size: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (url == null)
                gap
              else
                // While a list's own poster is on its way (a rating poster
                // drawn as it is asked for can take a while), Cinemeta's
                // shows, and the list's own replaces it once it comes. One
                // already kept here shows at once, with nothing in between.
                NetImage(url, failed: gap, retrying: gap, cacheWidth: (size.width * dpr).round(), frameBuilder: (_, child, frame, _) => frame == null ? (netImageKept(url) ? name : gap) : child),
              // A recent film in cinemas, or still to come, says so.
              if (m.type == 'movie')
                Positioned(
                  left: 8,
                  top: 8,
                  right: 8,
                  child: Align(alignment: Alignment.topLeft, child: WatchCinemaTag(m)),
                ),
            ],
          ),
        ),
      )),
    );
    // Its own pointer watch, as the lift's hover depends on the focus highlight
    // mode. The page's hover host opens the card once the pointer rests.
    final host = WatchHoverHost.maybeOf(context);
    if (host != null) out = MouseRegion(onEnter: (_) => host.near(m, context, true), onExit: (_) => host.near(m, context, false), child: out);
    return Semantics(label: m.name, button: true, excludeSemantics: true, child: out);
  }
}

/// Everything right of [left], and over and under the row, so a poster's hover can still rise.
class _FromEdge extends CustomClipper<Rect> {
  const _FromEdge(this.left);
  final double left;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(left.clamp(0, size.width), -200, size.width + 200, size.height + 200);
  @override
  bool shouldReclip(_FromEdge old) => old.left != left;
}

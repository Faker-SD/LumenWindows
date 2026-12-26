import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/art.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_episodes.dart' show watchStillArt;
import 'watch_go.dart';
import 'watch_hero.dart';
import 'watch_home_rows.dart' show watchPosterSize;
import 'watch_next.dart';
import 'watch_streams_ahead.dart';

// Room above and below the cards for their growth and focus ring.
const _lift = 10.0;

// How long a card waits for its episode's still before it shows the title's picture.
const _stillWait = Duration(milliseconds: 600);

/// Plays a film or episode, or opens its streams with [pick], with the title's page under them,
/// so Back lands on that page and Back again comes home. The page stays out of
/// sight until it is uncovered.
void watchOpenOverTitle(BuildContext context, String type, String id, {String? videoId, bool pick = false}) {
  final router = GoRouter.of(context);
  final path = pick ? watchPickPath(type, id, videoId: videoId) : watchPlayPath(context.storeOnce, type, id, videoId: videoId);
  final d = router.routerDelegate;
  void then() {
    d.removeListener(then);
    // Pushed from inside the router's own update, the next page would be lost.
    scheduleMicrotask(() => unawaited(router.push(path)));
  }

  d.addListener(then);
  unawaited(router.push(watchTitlePath(type, id)));
}

/// How Continue watching's cards look, per profile: "wide" pictures of where
/// the person stopped, or "poster" like the rows below (the owner's ask, 2026-11-11).
const watchContinueStylePref = 'watch.continue_style';

/// A card's picture: 320x180 on a PC, 268x151 on a TV; as posters, the rows' size.
Size _cardSize(BuildContext context, bool posters) => posters ? watchPosterSize(context) : (isTv ? const Size(268, 151) : const Size(320, 180));

/// The title a place belongs to, for the TV banner.
MetaPreview watchPreviewOf(WatchProgress w) => MetaPreview(id: w.id, type: w.type, name: w.name, poster: w.poster, background: w.background);

/// Home's first row: wide cards for everything started and not finished. A
/// card opens the streams for that film or episode; right-click, a long press
/// or the remote's menu key takes it off the row.
class WatchContinueRow extends StatelessWidget {
  const WatchContinueRow({super.key, required this.items, required this.side, this.firstNode, this.onFocusItem, this.wide = false});
  final List<WatchProgress> items;
  final double side;

  /// Wide whatever Movies' look says: Home's row (the owner, 2026-12-22: wide on Home, posters in Movies).
  final bool wide;

  /// Given to the first card, so a TV can start there.
  final FocusNode? firstNode;
  final ValueChanged<MetaPreview>? onFocusItem;

  @override
  Widget build(BuildContext context) {
    final posters = !wide && context.store.watchPref(watchContinueStylePref) == 'poster';
    final size = _cardSize(context, posters);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: Text(
            'Continue watching',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: wt(isTv ? 18 : 21, w: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12 - _lift),
        SizedBox(
          height: size.height + 56 + _lift * 2,
          child: Strip0.list(
            wheel: false,
            arrowsAt: _lift + size.height / 2,
            builder: (c) => ListView.separated(
              controller: c,
              scrollDirection: Axis.horizontal,
              clipBehavior: tvClip,
              padding: EdgeInsets.symmetric(horizontal: side, vertical: _lift),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) => _Card(items[i], size: size, posters: posters, node: i == 0 ? firstNode : null, onFocus: onFocusItem),
            ),
          ),
        ),
      ],
    );
  }
}

class _Card extends StatefulWidget {
  const _Card(this.w, {required this.size, this.posters = false, this.node, this.onFocus});
  final WatchProgress w;
  final Size size;

  /// The title's poster, not the episode's still.
  final bool posters;
  final FocusNode? node;
  final ValueChanged<MetaPreview>? onFocus;
  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  late final _own = FocusNode(debugLabel: 'watch continue ${widget.w.id}');

  // An episode's own still, from the show's details, which are kept from when
  // it played. The card waits a moment for it rather than swap pictures.
  String? _still;
  bool _waiting = false;
  int _ask = 0;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _readStill();
  }

  @override
  void didUpdateWidget(_Card old) {
    super.didUpdateWidget(old);
    if (old.w.id != widget.w.id || old.w.videoId != widget.w.videoId || old.posters != widget.posters) _readStill();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _own.dispose();
    super.dispose();
  }

  void _readStill() {
    final w = widget.w;
    final ask = ++_ask;
    _wait?.cancel();
    _still = null;
    // a film asks its details for its wide picture: the one kept was often its poster, cut down to fit (the owner,
    // 2026-12-21)
    final film = !widget.posters && w.type == 'movie';
    _waiting = film || !widget.posters && w.type != 'movie' && w.videoId != w.id;
    if (!_waiting) return;
    void done(String? still) {
      if (!mounted || ask != _ask || !_waiting) return;
      _wait?.cancel();
      setState(() {
        _still = still;
        _waiting = false;
      });
    }

    _wait = Timer(film ? const Duration(seconds: 4) : _stillWait, () => done(null));
    context.storeOnce
        .loadMeta(w.type, w.id)
        .then(
          (m) => done(film ? webArt(watchArt(watchSolidArt(m?.background), wide: true)) : watchStillArt(watchSolidArt(m?.videos.where((v) => v.id == w.videoId).firstOrNull?.thumbnail))),
          onError: (Object _) => done(null),
        );
  }

  // Opens the streams with the title's page under them, so Back goes there.
  void _open() {
    final w = widget.w;
    watchOpenOverTitle(context, w.type, w.id, videoId: w.videoId);
  }

  Future<void> _menu(BuildContext at) async {
    final store = context.storeOnce;
    final w = widget.w;
    final run = await showMenuBelow<VoidCallback>(at, [
      // A show waiting on its next episode is marked by its title page instead.
      if (!w.upNext) PopupMenuItem(value: () => store.markWatched(watchPreviewOf(w), [(w.videoId, w.label)]), child: const Text('Mark watched')),
      PopupMenuItem(
        value: () => watchOpenOverTitle(context, w.type, w.id, videoId: w.videoId, pick: true),
        child: const Text('Choose a source'),
      ),
      PopupMenuItem(value: () => store.forgetWatchProgress(w.type, w.id), child: const Text('Remove from Continue watching')),
    ]);
    if (run != null && mounted) run();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.w;
    final size = widget.size;
    // The episode's still, then the wide picture, then the poster, but never a
    // cut-out; as posters, the poster first.
    final title = widget.posters
        ? webArt(watchArt(watchSolidArt(w.poster))) ?? webArt(watchArt(watchSolidArt(w.background), wide: true))
        : webArt(watchArt(watchSolidArt(w.background), wide: true)) ?? webArt(watchArt(watchSolidArt(w.poster)));
    final url = _still ?? title;
    final decode = (size.width * MediaQuery.devicePixelRatioOf(context)).round();
    final gap = WArtGap(w.name);
    // A still that will not load gives way to the title's own picture.
    final failed = url != title && title != null ? NetImage(title, fit: BoxFit.cover, cacheWidth: decode, failed: gap) : gap;
    final line = w.upNext ? (w.label == null ? 'Next episode' : '${w.label} next') : [?w.label, leftText(w.left)].join(' · ');
    final node = widget.node ?? _own;
    // Resting on the card starts asking for the episode's streams.
    return StreamsAhead(
      type: w.type,
      id: w.id,
      videoId: w.videoId,
      child: Builder(
        builder: (at) => TvMenu(
          onMenu: () => _menu(at),
          child: GestureDetector(
            onSecondaryTap: () => _menu(at),
            onLongPress: isTv ? null : () => _menu(at),
            child: SizedBox(
              width: size.width,
              child: WFocus(
                focusNode: node,
                onTap: _open,
                ring: false,
                grow: isTv ? 1 : 1.05,
                onFocus: (v) {
                  if (v) widget.onFocus?.call(watchPreviewOf(w));
                },
                builder: (_, lit) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: motion(context, W0.focus),
                      width: size.width,
                      height: size.height,
                      clipBehavior: Clip.antiAlias,
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(wlook(context).posterRadius),
                        border: Border.all(color: lit ? W0.text : Colors.transparent, width: 2),
                      ),
                      decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(wlook(context).posterRadius)),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_waiting) const SizedBox.shrink() else if (url == null) gap else NetImage(url, fit: BoxFit.cover, cacheWidth: decode, failed: failed),
                          if (w.newEpisode) const Positioned(left: 10, top: 10, child: WatchNewMark()),
                          if (!w.upNext)
                            Positioned(
                              key: ValueKey('watch continue bar ${w.id}'),
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 4,
                              child: ColoredBox(
                                color: const Color(0x33FFFFFF),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: w.fraction,
                                  child: ColoredBox(color: progressTint(context)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      w.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: wt(16, w: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: wt(13, c: W0.text3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The small blue mark on a show whose next episode came out since the last
/// one was watched.
class WatchNewMark extends StatelessWidget {
  const WatchNewMark({super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xFF1D4ED8), borderRadius: BorderRadius.circular(6)),
    child: Text('New episode', style: wt(12, w: FontWeight.w700)),
  );
}

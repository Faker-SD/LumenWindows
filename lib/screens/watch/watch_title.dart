import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/smooth_wheel.dart';
import '../../ui/watch_look.dart';
import 'watch_clip_window.dart' show watchPlayClip;
import 'watch_download_progress.dart' show DownloadProgress;
import 'watch_ratings.dart' show WatchRatings;
import 'watch_release.dart';
import 'watch_episodes.dart';
import 'watch_go.dart';
import 'watch_next.dart';
import 'watch_streams_ahead.dart';
import 'watch_title_more.dart';
import 'watch_title_parts.dart';

/// Movies & Shows: one title's page. The picture fills the top, the details
/// sit at the hero's bottom left over a fade, and a series' seasons show just
/// under it on the first screen, as on Nuvio's desktop page.
/// It paints from the kept copy at once, then takes a newer one when it lands.
class WatchTitle extends StatefulWidget {
  const WatchTitle({super.key, required this.type, required this.id});
  final String type;
  final String id;
  @override
  State<WatchTitle> createState() => _WatchTitleState();
}

enum _Load { waiting, done, none, failed }

/// The page's sizes. On a PC these are Nuvio's desktop sizes from a window
/// 1400 wide and 1000 tall, eased down to 82% of them at 1000 wide or 700
/// tall, so a small window keeps everything inside it. A TV keeps its own.
class _Sizes {
  _Sizes(Size window) : k = isTv ? 1 : math.min(_ease(window.width, 1000, 1400), _ease(window.height, 700, 1000)), lines = window.height >= 860 ? 4 : 3;
  static double _ease(double v, double lo, double hi) => 0.82 + 0.18 * ((v - lo) / (hi - lo)).clamp(0.0, 1.0);

  /// How much of the full size the page uses, from 0.82 to 1.
  final double k;

  /// How many lines the description may take.
  final int lines;
  double get name => isTv ? 36 : 56 * k;
  double get logoW => isTv ? 480 : 560 * k;
  double get logoH => isTv ? 120 : 150 * k;
  double get meta => isTv ? 15.5 : 18 * k;
  double get kinds => isTv ? 15.5 : 16 * k;
  double get about => isTv ? 16 : 18 * k;
  double get aboutH => isTv ? 1.55 : 1.45;
  double get aboutW => isTv ? 760 : 640;
  double get play => isTv ? 17 : 18 * k;
  double get head => isTv ? 22 : 26 * k;
  double gap(double v) => v * k;
}

class _WatchTitleState extends State<WatchTitle> {
  final _back = FocusNode(debugLabel: 'watch back');
  final _play = FocusNode(debugLabel: 'watch play');
  final _addons = FocusNode(debugLabel: 'watch open addons');
  final _scroll = SmoothWheel();
  Meta? _meta;
  var _load = _Load.waiting;
  // The season in view. Picking one rebuilds only the seasons and episodes.
  final _season = ValueNotifier<int?>(null);
  int _ask = 0;
  // Continue watching opens a title's streams with this page under them. It
  // waits out of sight until Back uncovers it, so it never flashes up on the way.
  bool _seen = false;
  bool _top = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final top = ModalRoute.isCurrentOf(context) ?? true;
    if (top) _seen = true;
    // Uncovered, a remote starts here.
    if (top && !_top) _startFocus(_meta != null ? _play : _back);
    _top = top;
  }

  @override
  void didUpdateWidget(WatchTitle old) {
    super.didUpdateWidget(old);
    if (old.type != widget.type || old.id != widget.id) {
      _meta = null;
      _season.value = null;
      _fetch();
    }
  }

  @override
  void dispose() {
    _back.dispose();
    _play.dispose();
    _addons.dispose();
    _scroll.dispose();
    _season.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    final ask = ++_ask;
    final store = context.storeOnce;
    if (_load != _Load.waiting) setState(() => _load = _Load.waiting);
    final serves = store.watchAddons(enabledOnly: true).any((a) => a.manifest.serves('meta', widget.type, widget.id));
    final m = await store.loadMeta(
      widget.type,
      widget.id,
      onFresh: (m) {
        if (mounted && ask == _ask) _take(m);
      },
    );
    if (!mounted || ask != _ask) return;
    if (m != null) return _take(m);
    setState(() => _load = serves ? _Load.failed : _Load.none);
    _startFocus(_addons);
  }

  void _take(Meta m) {
    final first = _meta == null;
    setState(() {
      _meta = m;
      _load = _Load.done;
      final seasons = _seasonsOf(m);
      if (!seasons.contains(_season.value)) _season.value = seasons.firstOrNull;
    });
    if (first) _startFocus(_play);
  }

  // On a TV, focus that landed on the back key while the page was empty moves to
  // the first real thing once there is one.
  void _startFocus(FocusNode to) {
    if (!isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A page under another leaves focus to the one on top.
      if (!mounted || to.context == null || ModalRoute.isCurrentOf(context) == false) return;
      final f = FocusManager.instance.primaryFocus;
      if (f == null || f == _back || f is FocusScopeNode) to.requestFocus();
    });
  }

  List<int> _seasonsOf(Meta m) => m.type == 'movie' ? const [] : m.seasons;

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/watch');
    }
  }

  // On a PC the page lies under the folded panel too, so the picture reaches
  // the window's left edge; everything else keeps clear of the panel.
  // Movies' own folded panel is gone (Lumen's bar is beside the page): no room kept for it (the owner, 2026-12-21)
  double get _inset => 0;

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  @override
  Widget build(BuildContext context) => Offstage(offstage: !_seen, child: _body());

  Widget _body() => LayoutBuilder(
    builder: (context, box) {
      final m = _meta;
      final top = isTv ? tvSafe.top + 12 : W0.top;
      // As Nuvio: the hero takes about two thirds of the window, so a series'
      // seasons show under it on the first screen. It grows when its details
      // need more room.
      final hero = math.max(box.maxHeight * 0.64, 420.0);
      final sizes = _Sizes(box.biggest);
      final bg = wlook(context).background;
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: WatchTitleBackdrop(m, size: box.biggest, hero: hero),
          ),
          // Once the hero has scrolled away, the picture dims to about 15%.
          Positioned.fill(
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: _scroll,
                builder: (_, _) {
                  final f = (_offset / (hero * 0.7)).clamp(0.0, 1.0);
                  return f == 0 ? const SizedBox.shrink() : ColoredBox(color: bg.withValues(alpha: 0.85 * f));
                },
              ),
            ),
          ),
          Positioned.fill(
            child: _page(context, box, m, hero: hero, top: top, sizes: sizes),
          ),
          // Once the page moves, a soft fade at the top keeps the words that pass
          // under the back key from showing through it.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + 48 + 44,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: _scroll,
                builder: (_, _) {
                  final f = (_offset / 60).clamp(0.0, 1.0);
                  if (f == 0) return const SizedBox.shrink();
                  return DecoratedBox(
                    key: const ValueKey('watch top fade'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, .6, 1],
                        colors: [
                          bg.withValues(alpha: .96 * f),
                          bg.withValues(alpha: .82 * f),
                          bg.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: _inset + (isTv ? 24 : 28),
            top: top,
            child: WRound(Icons.arrow_back_rounded, tip: 'Back', size: 48, focusNode: _back, onTap: _leave),
          ),
        ],
      );
    },
  );

  Widget _page(BuildContext context, BoxConstraints box, Meta? m, {required double hero, required double top, required _Sizes sizes}) {
    final side = W0.side(context);
    final left = _inset + side;
    final textW = math.min(box.maxWidth - left - side, 760.0);
    final children = switch (_load) {
      // A series shows where its seasons and episodes will be, at their sizes.
      _Load.waiting when m == null => [WatchTitleWaiting(width: textW), if (widget.type != 'movie') WatchEpisodesWaiting(head: sizes.head, gap: sizes.gap(10))],
      _Load.none || _Load.failed when m == null => [WatchTitleMissing(failed: _load == _Load.failed, width: textW, node: _addons, onRetry: _fetch)],
      _ => _details(context, m!, textW, sizes),
    };
    return ListView(
      controller: _scroll,
      // The page ends where its last section does, with no bounce past it.
      physics: const ClampingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(left, 0, 0, 48),
      // Built well past the screen, so a remote can move Down into the rows below.
      scrollCacheExtent: const ScrollCacheExtent.pixels(1600),
      children: [
        // The hero: the details at its bottom left, 40 above its edge, and never
        // under the back key.
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: hero),
          child: Padding(
            padding: EdgeInsets.only(top: top + 48 + 20, bottom: 40),
            child: Align(alignment: Alignment.bottomLeft, child: children.first),
          ),
        ),
        ...children.skip(1),
      ],
    );
  }

  List<Widget> _details(BuildContext context, Meta m, double textW, _Sizes z) {
    final seasons = _seasonsOf(m);
    final realSeasons = seasons.where((s) => s > 0).length;
    final runtime = shortRuntime(m.runtime);
    // As Nuvio: "2026 · 9 Seasons · 1h 33m · [R] · IMDb 6.8", then "Crime • Science Fiction • Thriller".
    final facts = [
      if (m.releaseInfo != null) _Fact(m.releaseInfo!, strong: true),
      if (seasons.isNotEmpty && realSeasons > 0) _Fact(realSeasons == 1 ? '1 Season' : '$realSeasons Seasons', strong: true),
      if (runtime != null) _Fact(runtime, strong: true),
      if (m.certification != null) _Fact(m.certification!, boxed: true),
    ];
    final maker = m.director.isEmpty ? null : '${m.type == 'movie' ? 'Director' : 'Creator'}: ${m.director.take(2).join(', ')}';
    final kinds = [if (m.genres.isNotEmpty) m.genres.take(4).join(' • '), ?maker];
    final store = context.store;
    final watched = store.watchedVideos(m.type, m.id);
    final next = nextToWatch(m, store.watchProgress(m.type, m.id), watched: watched);
    return [
      SizedBox(
        width: textW,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Name(m, sizes: z, width: textW),
            if (facts.isNotEmpty) ...[SizedBox(height: z.gap(20)), _Line(facts, size: z.meta, weight: FontWeight.w700)],
            // All ratings on their own line; IMDb's alone when MDBList has none (owner, 2026-11-10).
            WatchRatings(id: m.id.split(':').first, show: m.type != 'movie', size: z.meta * 0.92, imdb: m.imdbRating),
            WatchReleaseNote(m, size: z.kinds, top: z.gap(12)),
            if (kinds.isNotEmpty) ...[
              SizedBox(height: z.gap(10)),
              _Line([for (final k in kinds) _Fact(k)], size: z.kinds),
            ],
            if (m.description != null) ...[
              SizedBox(height: z.gap(16)),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: z.aboutW),
                child: Text(
                  m.description!,
                  maxLines: z.lines,
                  overflow: TextOverflow.ellipsis,
                  style: wt(z.about, c: const Color(0xFFCFCFCF), height: z.aboutH),
                ),
              ),
            ],
            SizedBox(height: z.gap(28)),
            // Play, 56 tall, with the round keys beside it, in a row up to 520 wide.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TvStart(
                    child: SizedBox(
                      height: isTv ? 52 : 56,
                      child: StreamsAhead(
                        atOnce: true,
                        type: m.type,
                        id: m.id,
                        videoId: next.videoId,
                        child: WPlayPill(
                          next.label,
                          big: true,
                          textSize: z.play,
                          focusNode: _play,
                          onTap: () => watchPlay(context, m.type, m.id, videoId: next.videoId),
                        ),
                      ),
                    ),
                  ),
                  if (watchAutoplay(context.store) != 'off')
                    WRound(
                      Icons.video_library_outlined,
                      tip: 'Choose a source',
                      size: watchKeySize,
                      onTap: () => context.push(watchPickPath(m.type, m.id, videoId: next.videoId)),
                    ),
                  ...watchTitleKeys(context, m, season: _season, watched: watched),
                  // A piece of the film itself, with sound, as the hover card plays (the owner, 2026-11-10).
                  if (!isTv) WRound(Icons.smart_display_outlined, tip: 'Trailer', size: watchKeySize, onTap: () => watchPlayClip(context, m)),
                ],
              ),
            ),
            // How a film's download is going, under its keys (the owner, 2026-11-10).
            if (m.type == 'movie') SizedBox(width: 420, child: DownloadProgress(type: m.type, id: m.id, videoId: m.id)),
          ],
        ),
      ),
      if (seasons.isNotEmpty) WatchSeasonsAndEpisodes(m, season: _season, watched: watched, head: z.head, gap: z.gap(10)),
      ...watchTitleSections(context, m, width: textW, head: z.head),
    ];
  }
}

/// The logo, or the name in big letters when there is none or it fails. The
/// logo is asked for at its full size and decoded at the size it shows, then
/// fitted inside 560 by 150, resting on the line below it.
class _Name extends StatelessWidget {
  const _Name(this.m, {required this.sizes, required this.width});
  final Meta m;
  final _Sizes sizes;
  final double width;
  @override
  Widget build(BuildContext context) {
    Widget name(int lines) => Semantics(
      header: true,
      child: Text(
        m.name,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: wt(sizes.name, w: FontWeight.w800, height: 1.02, spacing: -0.5),
      ),
    );
    final logo = watchLogoArt(m.logo);
    if (logo == null) return name(3);
    final w = math.min(width, sizes.logoW);
    return SizedBox(
      height: sizes.logoH,
      child: Align(
        alignment: Alignment.bottomLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w, maxHeight: sizes.logoH),
          child: Semantics(
            label: m.name,
            header: true,
            image: true,
            child: NetImage(logo, fit: BoxFit.contain, cacheWidth: watchDecode(context, w), failed: name(2)),
          ),
        ),
      ),
    );
  }
}

class _Fact {
  const _Fact(this.text, {this.strong = false, this.boxed = false});
  final String text;
  final bool strong;

  /// An age rating, in a thin box.
  final bool boxed;
}

/// One line of details with dots between them, wrapping when the window is
/// narrow. [weight] is for every fact on it, when the whole line is strong.
class _Line extends StatelessWidget {
  const _Line(this.facts, {required this.size, this.weight});
  final List<_Fact> facts;
  final double size;
  final FontWeight? weight;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: size * 0.6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (i, f) in facts.indexed) ...[
        if (i > 0) Text('·', style: wt(size, c: W0.text3)),
        if (f.boxed)
          WRatingBox(f.text, key: const ValueKey('watch certification'), size: size * 0.8)
        else
          Text(
            f.text,
            style: wt(size, w: weight ?? (f.strong ? FontWeight.w700 : FontWeight.w400), c: f.strong ? W0.text : W0.text2),
          ),
      ],
    ],
  );
}

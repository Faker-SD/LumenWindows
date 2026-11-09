import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_filler.dart' show FillerKind;
import '../../core/addons/watch_next.dart' show outVideos;
import '../../core/data/filler_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/sources/failure.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_episodes.dart';
import 'watch_go.dart' show watchPlay;
import 'watch_title_more.dart';

/// The picture behind a title's page: anchored top right, with a long fade
/// from the left, and another that closes over the picture as the hero ends,
/// so the seasons below it sit on a calm ground. [hero] is how tall the
/// first screen's hero is.
class WatchTitleBackdrop extends StatelessWidget {
  const WatchTitleBackdrop(this.m, {super.key, required this.size, required this.hero});
  final Meta? m;
  final Size size;
  final double hero;
  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    // A 16:9 box that covers the page, held to its top right corner.
    final bg = wlook(context).background;
    final w = math.max(size.width, size.height * 16 / 9);
    final h = w * 9 / 16;
    // Asked for and decoded at the box's own size in pixels, never less.
    final art = watchBackdrop(m, screenWidth: w * ratio);
    final url = art.url;
    final end = (hero / math.max(size.height, 1)).clamp(0.3, 1.0);
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(child: ColoredBox(color: bg)),
        Positioned(
          right: 0,
          top: 0,
          width: w,
          height: h,
          child: AnimatedSwitcher(
            layoutBuilder: wCover,
            duration: motion(context, W0.hero),
            child: url == null
                ? DecoratedBox(
                    key: const ValueKey('no art'),
                    decoration: BoxDecoration(
                      gradient: RadialGradient(center: const Alignment(0.6, -0.5), radius: 0.9, colors: [W0.raised, bg]),
                    ),
                  )
                : _Art(url, key: ValueKey(url), fromPoster: art.fromPoster, width: (w * ratio).ceil(), bg: bg),
          ),
        ),
        // As Nuvio's desktop page: solid at the left edge, 98% at 12% of the
        // width, eased out to clear at the right.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                stops: const [0, .12, .3, .5, .72, 1],
                colors: [
                  for (final a in const [1.0, .98, .78, .48, .18, 0.0]) bg.withValues(alpha: a),
                ],
              ),
            ),
          ),
        ),
        // Clear through the top of the hero, closing to most of the way by its
        // bottom edge and all but solid at the window's.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, end * .5, end, 1],
                colors: [bg.withValues(alpha: 0), bg.withValues(alpha: .12), bg.withValues(alpha: .72), bg.withValues(alpha: .94)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The picture itself. A poster standing in for a missing wide picture would
/// be cropped to a strip of face, so it is softened and dimmed into a
/// backdrop instead: blurred on a PC, and only dimmed on a TV, which can't
/// afford the blur.
class _Art extends StatelessWidget {
  const _Art(this.url, {super.key, required this.fromPoster, required this.width, required this.bg});
  final String url;
  final bool fromPoster;
  final int width;
  final Color bg;
  @override
  Widget build(BuildContext context) {
    final image = NetImage(url, fit: BoxFit.cover, cacheWidth: fromPoster ? 780 : width, failed: const WArtGap(''));
    if (!fromPoster) return image;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (isTv) image else ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28), child: image),
        ColoredBox(color: bg.withValues(alpha: isTv ? 0.62 : 0.45)),
      ],
    );
  }
}

/// A series' seasons and the picked season's episodes. Picking a season
/// rebuilds only this, never the rest of the page, and a season the pointer
/// rests on, or focus reaches, starts loading its first pictures before the
/// click lands.
class WatchSeasonsAndEpisodes extends StatelessWidget {
  const WatchSeasonsAndEpisodes(this.m, {super.key, required this.season, required this.watched, required this.head, required this.gap});
  final Meta m;
  final ValueNotifier<int?> season;
  final Set<String> watched;

  /// The size of the Seasons heading, and the room under it.
  final double head;
  final double gap;
  @override
  Widget build(BuildContext context) {
    final seasons = m.seasons;
    // Each season's own poster, asked for at the size a tile needs.
    final posters = {for (final e in m.seasonPosters.entries) e.key: ?watchSeasonArt(e.value)};
    final poster = watchSeasonArt(m.poster);
    final bySeason = <int?, List<MetaVideo>>{};
    for (final v in m.videos) {
      (bySeason[v.season] ??= []).add(v);
    }
    return ValueListenableBuilder<int?>(
      valueListenable: season,
      builder: (context, picked, _) {
        if (picked == null) return const SizedBox.shrink();
        final store = context.store;
        final episodes = bySeason[picked] ?? const <MetaVideo>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Seasons', style: wt(head, w: FontWeight.w700)),
            SizedBox(height: gap),
            WatchSeasons(seasons: seasons, picked: picked, onPick: (s) => season.value = s, onNear: (s) => warmEpisodes(context, bySeason[s] ?? const []), posters: posters, poster: poster),
            const SizedBox(height: 16),
            FutureBuilder<Map<String, FillerKind>>(
              future: store.watchFiller(m),
              builder: (_, filler) => WatchEpisodes(
                key: ValueKey('season $picked'),
                episodes: episodes,
                runtime: m.runtime,
                progress: {
                  for (final v in episodes)
                    if (store.watchProgress(m.type, m.id, videoId: v.id) case final w?) v.id: w.fraction,
                },
                onOpen: (v) => watchPlay(context, m.type, m.id, videoId: v.id),
                watched: watched,
                filler: filler.data ?? const {},
                aired: outVideos(m.videos, DateTime.now().toUtc()),
                onMenu: (v, at) => watchEpisodeMenu(at, m, v, watched),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// While the details are on their way: soft shapes where they will be, and one quiet line.
class WatchTitleWaiting extends StatelessWidget {
  const WatchTitleWaiting({super.key, required this.width});
  final double width;
  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(h / 2.5)),
    );
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(math.min(width * 0.8, 460), 64),
          const SizedBox(height: 22),
          bar(math.min(width * 0.5, 260), 16),
          const SizedBox(height: 16),
          bar(width * 0.95, 14),
          const SizedBox(height: 10),
          bar(width * 0.8, 14),
          const SizedBox(height: 28),
          Text('Getting the details from your addons', style: wt(14, c: W0.text3)),
        ],
      ),
    );
  }
}

/// No addon could give this title's details: none serves them, or none answered.
class WatchTitleMissing extends StatelessWidget {
  const WatchTitleMissing({super.key, required this.failed, required this.width, required this.node, required this.onRetry});
  final bool failed;
  final double width;
  final FocusNode node;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(failed ? 'No details yet' : 'No details for this title', style: wt(28, w: FontWeight.w800)),
        const SizedBox(height: 12),
        Text(failed ? addonFailure(AddonProblem.unreachable) : 'None of your addons has details for this title.', style: wt(16, c: W0.text2, height: 1.5)),
        const SizedBox(height: 22),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (failed)
              TvStart(
                child: WPill('Try again', icon: Icons.refresh_rounded, focusNode: node, onTap: onRetry),
              )
            else
              TvStart(
                child: WPill('Open addons', icon: Icons.extension_outlined, focusNode: node, onTap: () => context.go('/watch/addons')),
              ),
          ],
        ),
      ],
    ),
  );
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/settings_data.dart' show sizeText;
import '../../core/data/watch_download_data.dart';
import '../../core/downloads/downloader.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_film.dart' show watchDownloadFilmPath;
import 'watch_download_play.dart';
import 'watch_hero.dart' show watchArt, titleLogo;
import 'watch_home_rows.dart' show watchPosterSize;
import 'watch_stream_rows.dart' show qualityText;

// Movies & Shows' Downloads: what is on its way, then series and films kept on
// this PC. A series opens by season. ADR 0019.

enum _Kind { all, movies, series }

/// "18.4 MB/s".
String speedText(double bytesPerSecond) => '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';

/// "about 45 s left", "about 3 min left", "about 1 h 20 min left".
String leftAt(int bytesLeft, double speed) {
  if (speed <= 0) return '';
  final s = (bytesLeft / speed).round();
  if (s < 60) return 'about $s s left';
  if (s < 3600) return 'about ${(s / 60).ceil()} min left';
  return 'about ${s ~/ 3600} h ${(s % 3600) ~/ 60} min left';
}

/// What a download says under its name while it is not yet kept.
String downloadLine(WatchDownload d, DownloadLive? live) {
  final q = qualityText(d.quality);
  final got = live?.got ?? d.got;
  final size = live?.size ?? d.size;
  final amount = size == null ? (got > 0 ? sizeText(got) : null) : '${sizeText(got)} of ${sizeText(size)}';
  return switch (d.state) {
    DownloadState.downloading when live != null => [?amount, if (live.speed > 0) speedText(live.speed), if (size != null && live.speed > 0) leftAt(size - got, live.speed), ?q].join(' · '),
    DownloadState.downloading || DownloadState.queued => ['Waiting', ?amount].join(' · '),
    DownloadState.paused => ['Paused', ?amount].join(' · '),
    DownloadState.failed => d.problem ?? 'Stopped',
    DownloadState.done => [?q, if (size != null) sizeText(size)].join(' · '),
  };
}

/// A show's kept episodes.
typedef DownloadShow = ({String id, List<WatchDownload> episodes});

class WatchDownloads extends StatefulWidget {
  const WatchDownloads({super.key});
  @override
  State<WatchDownloads> createState() => _WatchDownloadsState();
}

class _WatchDownloadsState extends State<WatchDownloads> {
  var _kind = _Kind.all;

  // Films ('f:' and the id) and whole series ('s:' and the id) picked to
  // delete, while picking. Null when not picking.
  Set<String>? _picked;

  void _toggle(String key) => setState(() => _picked!.contains(key) ? _picked!.remove(key) : _picked!.add(key));
  late final Future<int?> _free = downloadFreeSpace(Downloader.of(context.storeOnce).root);

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final dl = Downloader.of(s);
    final all = s.downloads();
    final going = [for (final d in all) if (!d.done) d];
    final kept = [for (final d in all) if (d.done) d];
    final films = [for (final d in kept) if (!d.isEpisode) d]..sort((a, b) => (b.doneAt ?? 0).compareTo(a.doneAt ?? 0));
    final shows = <String, List<WatchDownload>>{};
    for (final d in kept.where((d) => d.isEpisode)) {
      shows.putIfAbsent(d.id, () => []).add(d);
    }
    final side = W0.side(context);
    final showFilms = _kind != _Kind.series && films.isNotEmpty;
    final showShows = _kind != _Kind.movies && shows.isNotEmpty;
    return LayoutBuilder(
      builder: (context, box) {
        final poster = watchPosterSize(context);
        const gap = 18.0;
        final cols = math.max(1, ((box.maxWidth - side * 2 + gap) / (poster.width + gap)).floor());
        final wideW = math.min(360.0, (box.maxWidth - side * 2 - gap * 2) / 3);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top, side, 8),
              sliver: SliverToBoxAdapter(child: _head(kept, all.isEmpty, [if (showShows) for (final k in shows.keys) 's:$k', if (showFilms) for (final d in films) 'f:${d.id}'])),
            ),
            if (all.isEmpty)
              SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: const SliverToBoxAdapter(child: _Empty())),
            if (going.isNotEmpty) ...[
              _label(side, 'Downloading · ${going.where((d) => d.state == DownloadState.downloading).length} of ${going.length}'),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: SliverList.builder(
                  itemCount: going.length,
                  itemBuilder: (_, i) => ListenableBuilder(listenable: dl, builder: (_, _) => DownloadRow(going[i], live: dl.liveOf(going[i]))),
                ),
              ),
            ],
            if (showShows) ...[
              _label(side, 'Series'),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: SliverToBoxAdapter(
                  child: Wrap(
                    spacing: gap,
                    runSpacing: 22,
                    children: [for (final e in shows.entries) _ShowCard((id: e.key, episodes: e.value), width: wideW, picked: _picked?.contains('s:${e.key}'), onPick: () => _toggle('s:${e.key}'))],
                  ),
                ),
              ),
            ],
            if (showFilms) ...[
              _label(side, 'Movies'),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: gap, mainAxisSpacing: 22, mainAxisExtent: poster.height + 52),
                  delegate: SliverChildBuilderDelegate((_, i) => Align(alignment: Alignment.topLeft, child: _FilmPoster(films[i], size: poster, picked: _picked?.contains('f:${films[i].id}'), onPick: () => _toggle('f:${films[i].id}'))), childCount: films.length),
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 56)),
          ],
        );
      },
    );
  }

  Widget _label(double side, String text) => SliverPadding(
    padding: EdgeInsets.fromLTRB(side, 26, side, 10),
    sliver: SliverToBoxAdapter(child: Text(text, style: wt(18, w: FontWeight.w700))),
  );

  Future<void> _deletePicked(List<WatchDownload> kept) async {
    final picked = _picked ?? const {};
    final ds = [for (final d in kept) if (picked.contains(d.isEpisode ? 's:${d.id}' : 'f:${d.id}')) d];
    if (ds.isEmpty) return;
    final shows = picked.where((k) => k.startsWith('s:')).length;
    final films = picked.length - shows;
    final what = [if (films > 0) '$films ${films == 1 ? 'movie' : 'movies'}', if (shows > 0) '$shows series'].join(' and ');
    if (await askRemoveDownload(context, ds, what: what) && mounted) setState(() => _picked = null);
  }

  Widget _head(List<WatchDownload> kept, bool empty, List<String> inView) {
    final eps = kept.where((d) => d.isEpisode).length;
    final films = kept.length - eps;
    final bytes = kept.fold<int>(0, (n, d) => n + (d.size ?? d.got));
    final root = Downloader.of(context.storeOnce).root;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: Text('Downloads', style: wt(isTv ? 28 : 32, w: FontWeight.w800))),
            WPill('Open folder', icon: Icons.folder_open_rounded, onTap: () => openFolder(root)),
          ],
        ),
        const SizedBox(height: 6),
        FutureBuilder<int?>(
          future: _free,
          builder: (_, free) => Text(
            [
              if (kept.isNotEmpty) [if (eps > 0) '$eps ${eps == 1 ? 'episode' : 'episodes'}', if (films > 0) '$films ${films == 1 ? 'movie' : 'movies'}'].join(' and '),
              if (kept.isNotEmpty) '${sizeText(bytes)} on this PC',
              if (free.data case final f?) '${sizeText(f)} free',
            ].join(' · '),
            style: wt(14, c: W0.text2),
          ),
        ),
        if (!empty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final k in _Kind.values)
                WPill(
                  switch (k) {
                    _Kind.all => 'All',
                    _Kind.movies => 'Movies',
                    _Kind.series => 'Series',
                  },
                  on: _kind == k,
                  onTap: () => setState(() => _kind = k),
                ),
              if (_picked == null && kept.isNotEmpty) WPill('Select', icon: Icons.check_circle_outline_rounded, onTap: () => setState(() => _picked = {})),
            ],
          ),
          if (_picked case final picked?) ...[
            const SizedBox(height: 14),
            DownloadPickBar(
              count: picked.length,
              allPicked: inView.isNotEmpty && inView.every(picked.contains),
              onAll: () => setState(() => inView.every(picked.contains) ? picked.removeAll(inView) : picked.addAll(inView)),
              onDelete: () => _deletePicked(kept),
              onDone: () => setState(() => _picked = null),
            ),
          ],
        ],
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Keep movies and episodes on this PC', style: wt(20, w: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Right-click a stream, or press Download on a title\'s page, and it comes here to watch with no internet.', style: wt(15, c: W0.text2)),
      ],
    ),
  );
}

/// While picking downloads to delete: how many are picked, picking all of
/// what is in view (or the watched ones, where that means something), Delete
/// and Done.
class DownloadPickBar extends StatelessWidget {
  const DownloadPickBar({super.key, required this.count, required this.allPicked, required this.onAll, required this.onDelete, required this.onDone, this.onWatched});
  final int count;
  final bool allPicked;
  final VoidCallback onAll;
  final VoidCallback onDelete;
  final VoidCallback onDone;
  final VoidCallback? onWatched;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Padding(padding: const EdgeInsets.only(right: 6), child: Text(count == 0 ? 'Pick what to delete' : '$count picked', style: wt(15, w: FontWeight.w600))),
      WPill(allPicked ? 'Pick none' : 'Pick all', icon: allPicked ? Icons.remove_done_rounded : Icons.done_all_rounded, onTap: onAll),
      if (onWatched case final watched?) WPill('Pick watched', icon: Icons.visibility_rounded, onTap: watched),
      if (count > 0) WPill('Delete $count', icon: Icons.delete_outline_rounded, on: true, onTap: onDelete),
      WPill('Done', onTap: onDone),
    ],
  );
}

/// The round tick on something that can be picked.
Widget pickMark(bool on) => AnimatedContainer(
  duration: W0.focus,
  width: 26,
  height: 26,
  decoration: BoxDecoration(shape: BoxShape.circle, color: on ? W0.accent : const Color(0x66000000), border: Border.all(color: on ? W0.accent : W0.text2, width: 2)),
  child: on ? const Icon(Icons.check_rounded, size: 18, color: W0.onAccent) : null,
);

/// The picture for a download: an episode's still, else the wide picture.
Widget downloadArt(BuildContext context, WatchDownload d, {required double width, required double height, bool tall = false}) {
  final url = webArt(watchArt(tall ? d.poster : (d.thumb ?? d.background ?? d.poster), wide: !tall));
  final gap = WArtGap(d.name);
  return SizedBox(
    width: width,
    height: height,
    child: url == null ? gap : NetImage(url, failed: gap, cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round()),
  );
}

/// One download on its way: its picture, name, bar and what it is doing,
/// with Pause or Resume, Retry, and Cancel.
class DownloadRow extends StatelessWidget {
  const DownloadRow(this.d, {super.key, this.live});
  final WatchDownload d;
  final DownloadLive? live;

  @override
  Widget build(BuildContext context) {
    final dl = Downloader.of(context.storeOnce);
    final title = d.isEpisode ? [d.name, d.episodeLabel, ?d.episodeName].join(' · ') : d.name;
    final failed = d.state == DownloadState.failed;
    final fraction = live != null && (live!.size ?? 0) > 0 ? live!.got / live!.size! : d.fraction;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: W0.line, width: 0.5))),
      child: Row(
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: downloadArt(context, d, width: 112, height: 63)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600)),
                if (!failed && fraction != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: fraction.clamp(0, 1), minHeight: 4, backgroundColor: W0.variant, color: d.state == DownloadState.paused ? W0.text3 : W0.accent),
                  ),
                ],
                const SizedBox(height: 6),
                Text(downloadLine(d, live), maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(13, c: failed ? const Color(0xFFFF8A80) : W0.text3)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (d.state == DownloadState.downloading || d.state == DownloadState.queued)
            WRound(Icons.pause_rounded, tip: 'Pause', size: 40, onTap: () => dl.pause(d))
          else if (d.state == DownloadState.paused)
            WRound(Icons.play_arrow_rounded, tip: 'Resume', size: 40, onTap: () => dl.resume(d))
          else if (failed)
            WRound(Icons.refresh_rounded, tip: 'Retry', size: 40, onTap: () => dl.resume(d)),
          const SizedBox(width: 8),
          WRound(Icons.close_rounded, tip: 'Cancel', size: 40, onTap: () => askRemoveDownload(context, [d], what: 'this download')),
        ],
      ),
    );
  }
}

/// A series kept on this PC: its wide picture with its logo, and how much.
class _ShowCard extends StatelessWidget {
  const _ShowCard(this.show, {required this.width, this.picked, this.onPick});
  final bool? picked;
  final VoidCallback? onPick;
  final DownloadShow show;
  final double width;

  @override
  Widget build(BuildContext context) {
    final eps = show.episodes;
    final d = eps.first;
    final seasons = eps.map((e) => e.season).toSet().length;
    final bytes = eps.fold<int>(0, (n, e) => n + (e.size ?? e.got));
    final logo = titleLogo(downloadMeta(d));
    final h = width * 9 / 16;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A right click deletes the whole show, or opens its page (the owner, 2026-11-10).
          Builder(
            builder: (at) => GestureDetector(
            onSecondaryTap: () => downloadMenu(at, eps),
            child: Semantics(
            label: d.name,
            button: true,
            excludeSemantics: true,
            child: WFocus(
              onTap: picked == null ? () => context.push('$watchDownloadShowPath/${Uri.encodeComponent(show.id)}') : onPick,
              radius: W0.posterR,
              grow: 1.03,
              builder: (_, _) => ClipRRect(
                borderRadius: BorderRadius.circular(W0.posterR),
                child: Stack(
                  children: [
                    downloadArt(context, d.copyWithoutThumb, width: width, height: h),
                    if (picked case final on?) Positioned(left: 10, top: 10, child: pickMark(on)),
                    const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xAA000000)])))),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 10,
                      child: logo == null
                          ? Text(d.name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(18, w: FontWeight.w800, height: 1))
                          : Align(alignment: Alignment.bottomLeft, child: ConstrainedBox(constraints: BoxConstraints(maxHeight: h * 0.32, maxWidth: width * 0.6), child: NetImage(logo, fit: BoxFit.contain, failed: Text(d.name, style: wt(16, w: FontWeight.w800))))),
                    ),
                  ],
                ),
              ),
            ),
          ),
            ),
          ),
          const SizedBox(height: 8),
          Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(14, w: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('$seasons ${seasons == 1 ? 'season' : 'seasons'} · ${eps.length} ${eps.length == 1 ? 'episode' : 'episodes'} · ${sizeText(bytes)}', style: wt(12.5, c: W0.text3)),
        ],
      ),
    );
  }
}

const watchDownloadShowPath = '/watch/downloads/show';

/// A film kept on this PC: Play from its poster, more on a right-click.
class _FilmPoster extends StatelessWidget {
  const _FilmPoster(this.d, {required this.size, this.picked, this.onPick});
  final bool? picked;
  final VoidCallback? onPick;
  final WatchDownload d;
  final Size size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size.width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Builder(
          builder: (at) => TvMenu(
            onMenu: () => downloadMenu(at, [d]),
            child: GestureDetector(
              onSecondaryTap: () => downloadMenu(at, [d]),
              child: Semantics(
                label: d.name,
                button: true,
                excludeSemantics: true,
                child: WFocus(
                  // Its own page, as a show's: Play, its page, its folder, Delete (owner, 2026-11-10).
                  onTap: picked == null ? () => context.push('$watchDownloadFilmPath/${Uri.encodeComponent(d.id)}') : onPick,
                  radius: wlook(context).posterRadius,
                  grow: 1.045,
                  builder: (_, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(wlook(context).posterRadius),
                    child: Stack(children: [downloadArt(context, d, width: size.width, height: size.height, tall: true), if (picked case final on?) Positioned(left: 10, top: 10, child: pickMark(on))]),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(14, w: FontWeight.w600)),
        const SizedBox(height: 2),
        Text([?RegExp(r'\d{4}').firstMatch(d.year ?? '')?[0], downloadLine(d, null)].where((t) => t.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text3)),
      ],
    ),
  );
}

/// What a kept film or episode can do: play, open its page, show its file, or go.
Future<void> downloadMenu(BuildContext at, List<WatchDownload> ds) async {
  final d = ds.first;
  final run = await showMenuBelow<VoidCallback>(at, [
    if (ds.length == 1) PopupMenuItem(value: () => playDownload(at, d), child: const Text('Play')),
    PopupMenuItem(value: () => at.push('/watch/title/${Uri.encodeComponent(d.type)}/${Uri.encodeComponent(d.id)}'), child: const Text('Open its page')),
    if (ds.length == 1 && d.path != null) PopupMenuItem(value: () => showInFolder(d.path!), child: const Text('Show in folder')),
    PopupMenuItem(value: () => askRemoveDownload(at, ds, what: ds.length == 1 ? (d.isEpisode ? '${d.name} ${d.episodeLabel}' : d.name) : '${ds.length} episodes'), child: const Text('Delete')),
  ]);
  if (run != null && at.mounted) run();
}

extension on WatchDownload {
  /// The show's own picture for its card, not one episode's still.
  WatchDownload get copyWithoutThumb => WatchDownload(type: type, id: id, videoId: videoId, name: name, poster: poster, background: background, logo: logo);
}

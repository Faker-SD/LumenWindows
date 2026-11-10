import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/settings_data.dart' show sizeText;
import '../../core/data/watch_download_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_more.dart';
import 'watch_download_play.dart';
import 'watch_downloads.dart';
import 'watch_episodes.dart' show seasonName;
import 'watch_next.dart' show leftText;

/// One series kept on this PC, by season: each episode with its size and
/// quality, how far it was watched, Play and a menu. ADR 0019.
class WatchDownloadShow extends StatefulWidget {
  const WatchDownloadShow({super.key, required this.id});
  final String id;
  @override
  State<WatchDownloadShow> createState() => _WatchDownloadShowState();
}

class _WatchDownloadShowState extends State<WatchDownloadShow> {
  int? _season;

  // Every episode of the season, to download more from here.
  bool _more = false;

  // The episodes picked to delete, while picking. Null when not picking.
  Set<String>? _picked;

  Future<void> _deletePicked(List<WatchDownload> eps) async {
    final picked = [for (final d in eps) if (_picked?.contains(d.videoId) ?? false) d];
    if (picked.isEmpty) return;
    final gone = await askRemoveDownload(context, picked, what: picked.length == 1 ? '${picked.first.name} ${picked.first.episodeLabel}' : '${picked.length} episodes');
    if (gone && mounted) setState(() => _picked = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final eps = [for (final d in s.downloads()) if (d.done && d.isEpisode && d.id == widget.id) d]
      ..sort((a, b) => a.season != b.season ? a.season!.compareTo(b.season!) : a.episode!.compareTo(b.episode!));
    final side = W0.side(context);
    if (eps.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(side, W0.top, side, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WPill('Downloads', icon: Icons.arrow_back_rounded, onTap: () => context.canPop() ? context.pop() : context.go('/watch/downloads')),
            const SizedBox(height: 24),
            Text('Nothing of this series is on this PC now.', style: wt(18, w: FontWeight.w700)),
          ],
        ),
      );
    }
    final seasons = [...{for (final d in eps) d.season!}];
    final season = seasons.contains(_season) ? _season! : seasons.first;
    final shown = [for (final d in eps) if (d.season == season) d];
    final first = eps.first;
    final bytes = eps.fold<int>(0, (n, d) => n + (d.size ?? d.got));
    final seasonBytes = shown.fold<int>(0, (n, d) => n + (d.size ?? d.got));
    final watched = s.watchedVideos(first.type, first.id);
    return ListView(
      padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top, side, 56),
      children: [
        Align(alignment: Alignment.centerLeft, child: WPill('Downloads', icon: Icons.arrow_back_rounded, onTap: () => context.canPop() ? context.pop() : context.go('/watch/downloads'))),
        const SizedBox(height: 22),
        Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(10), child: downloadArt(context, WatchDownload(type: first.type, id: first.id, videoId: first.id, name: first.name, poster: first.poster, background: first.background), width: 176, height: 99)),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(first.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(28, w: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('${eps.length} ${eps.length == 1 ? 'episode' : 'episodes'} · ${sizeText(bytes)}', style: wt(14, c: W0.text2)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final n in seasons) WPill(seasonName(n), on: n == season, onTap: () => setState(() => _season = n)),
            if (_picked == null) ...[
              WPill(_more ? 'Downloaded' : 'Download more episodes', icon: _more ? Icons.download_done_rounded : Icons.download_rounded, on: !_more, onTap: () => setState(() => _more = !_more)),
              WPill('Select', icon: Icons.check_circle_outline_rounded, onTap: () => setState(() => _picked = {})),
              WPill('Open its page', icon: Icons.open_in_new_rounded, onTap: () => context.push('/watch/title/${Uri.encodeComponent(first.type)}/${Uri.encodeComponent(first.id)}')),
              WPill('Delete all', icon: Icons.delete_outline_rounded, onTap: () => askRemoveDownload(context, eps, what: 'all of ${first.name}')),
            ],
          ],
        ),
        if (_picked case final picked?) ...[
          const SizedBox(height: 14),
          DownloadPickBar(
            count: picked.length,
            allPicked: shown.every((d) => picked.contains(d.videoId)),
            onAll: () => setState(() => shown.every((d) => picked.contains(d.videoId)) ? picked.removeAll(shown.map((d) => d.videoId)) : picked.addAll(shown.map((d) => d.videoId))),
            onWatched: watched.isEmpty ? null : () => setState(() => picked.addAll([for (final d in shown) if (watched.contains(d.videoId)) d.videoId])),
            onDelete: () => _deletePicked(eps),
            onDone: () => setState(() => _picked = null),
          ),
        ],
        const SizedBox(height: 26),
        if (_more)
          DownloadMoreEpisodes(key: ValueKey(season), type: first.type, id: first.id, season: season)
        else ...[
        Row(
          children: [
            Expanded(child: Text('${seasonName(season)} · ${shown.length} ${shown.length == 1 ? 'episode' : 'episodes'} · ${sizeText(seasonBytes)}', style: wt(18, w: FontWeight.w700))),
            if (seasons.length > 1 && _picked == null) WPill('Delete season', icon: Icons.delete_outline_rounded, onTap: () => askRemoveDownload(context, shown, what: '${first.name} ${seasonName(season).toLowerCase()}')),
          ],
        ),
        const SizedBox(height: 10),
        for (final d in shown)
          _EpisodeRow(
            d,
            watched: watched.contains(d.videoId),
            picked: _picked?.contains(d.videoId),
            onPick: () => setState(() => _picked!.contains(d.videoId) ? _picked!.remove(d.videoId) : _picked!.add(d.videoId)),
          ),
        ],
      ],
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow(this.d, {required this.watched, this.picked, this.onPick});
  final WatchDownload d;
  final bool watched;

  /// While picking: whether this one is picked. Null when not picking.
  final bool? picked;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final at = watched ? null : context.store.watchProgress(d.type, d.id, videoId: d.videoId);
    final part = at != null && at.videoId == d.videoId && !at.done && at.lenMs > 0 ? at.posMs / at.lenMs : null;
    final line = [
      downloadLine(d, null),
      if (watched) 'watched' else if (part != null) leftText(Duration(milliseconds: at!.lenMs - at.posMs)),
    ].where((t) => t.isNotEmpty).join(' · ');
    return Builder(
      builder: (menuAt) => TvMenu(
        onMenu: () => downloadMenu(menuAt, [d]),
        child: GestureDetector(
          onSecondaryTap: () => downloadMenu(menuAt, [d]),
          child: WFocus(
            onTap: picked == null ? () => playDownload(context, d) : onPick,
            radius: 12,
            grow: 1.01,
            builder: (_, lit) => AnimatedContainer(
              duration: motion(context, W0.focus),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(color: lit || (picked ?? false) ? W0.hover : Colors.transparent, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  if (picked case final on?) ...[pickMark(on), const SizedBox(width: 14)],
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      children: [
                        downloadArt(context, d, width: 144, height: 81),
                        if (part != null)
                          Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: part.clamp(0, 1), minHeight: 3, backgroundColor: const Color(0x66000000), color: W0.accent)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${d.episode}. ${d.episodeName ?? 'Episode ${d.episode}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600, c: watched ? W0.text2 : W0.text)),
                        const SizedBox(height: 4),
                        Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(13, c: W0.text3)),
                      ],
                    ),
                  ),
                  if (picked == null) ...[
                    const SizedBox(width: 12),
                    WRound(Icons.play_arrow_rounded, tip: 'Play', size: 40, onTap: () => playDownload(context, d)),
                    const SizedBox(width: 8),
                    Builder(builder: (b) => WRound(Icons.more_horiz_rounded, tip: 'More', size: 40, onTap: () => downloadMenu(b, [d]))),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

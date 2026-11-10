import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_next.dart' show outVideos;
import '../../core/addons/watch_rows.dart';
import '../../core/data/watch_download_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_download_keys.dart';
import 'watch_download_progress.dart';
import 'watch_downloads.dart' show downloadMenu;
import 'watch_episodes.dart' show seasonName;

/// Episodes, on a downloaded show's page: every episode of the season out so
/// far, each with its own Download beside it, as Crunchyroll's list (the
/// owner's ask, 2026-11-10). A kept one says so; one on its way shows its bar.
class DownloadMoreEpisodes extends StatefulWidget {
  const DownloadMoreEpisodes({super.key, required this.type, required this.id, required this.season});
  final String type;
  final String id;
  final int season;
  @override
  State<DownloadMoreEpisodes> createState() => _DownloadMoreEpisodesState();
}

class _DownloadMoreEpisodesState extends State<DownloadMoreEpisodes> {
  late final Future<Meta?> _meta = context.storeOnce.loadMeta(widget.type, widget.id);
  late int _season = widget.season;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _meta,
    builder: (_, got) {
      final m = got.data;
      if (m == null) {
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Text(got.connectionState == ConnectionState.done ? 'Its episodes could not be read.' : 'Reading its episodes…', style: wt(14, c: W0.text2)),
        );
      }
      final out = outVideos(m.videos, DateTime.now().toUtc());
      // Every season out so far, specials last, to pick from.
      final seasons = {for (final v in m.videos) if (v.season != null && out.contains(v.id)) v.season!}.toList()..sort((a, b) => a == 0 ? 1 : (b == 0 ? -1 : a.compareTo(b)));
      final season = seasons.contains(_season) ? _season : (seasons.firstOrNull ?? _season);
      final eps = [for (final v in m.videos) if (v.season == season && v.episode != null && out.contains(v.id)) v]..sort((a, b) => a.episode!.compareTo(b.episode!));
      final s = context.store;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (seasons.length > 1) ...[
            Wrap(spacing: 10, runSpacing: 10, children: [for (final n in seasons) WPill(seasonName(n), on: n == season, onTap: () => setState(() => _season = n))]),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(child: Text('${seasonName(season)} · ${eps.length} episodes', style: wt(18, w: FontWeight.w700))),
              WPill('Download all', icon: Icons.download_rounded, onTap: () => downloadEpisodes(context, m, [for (final v in eps) if (s.downloadOf(m.type, m.id, v.id) == null) v], what: '${m.name} ${seasonName(season).toLowerCase()}')),
            ],
          ),
          const SizedBox(height: 10),
          for (final v in eps) _Row(m, v),
        ],
      );
    },
  );
}

class _Row extends StatelessWidget {
  const _Row(this.m, this.v);
  final Meta m;
  final MetaVideo v;

  @override
  Widget build(BuildContext context) {
    final d = context.store.downloadOf(m.type, m.id, v.id);
    final kept = d != null && d.done;
    final going = d != null && !d.done && d.state != DownloadState.failed;
    final pic = v.thumbnail ?? m.background ?? m.poster;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: 176, height: 99, child: pic == null ? const ColoredBox(color: W0.card) : NetImage(pic, fit: BoxFit.cover, failed: const ColoredBox(color: W0.card))),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                Text('${v.episode}. ${v.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15.5, w: FontWeight.w600)),
                if (v.overview case final o?) ...[const SizedBox(height: 4), Text(o, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(13, c: W0.text3))],
                if (going) DownloadProgress(type: m.type, id: m.id, videoId: v.id),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: kept
                // A click on a kept one: Play, its folder or Delete (the owner, 2026-11-10).
                ? Builder(builder: (at) => WRound(Icons.download_done_rounded, tip: 'On this PC', size: 44, onTap: () => downloadMenu(at, [d])))
                : going
                ? const Icon(Icons.downloading_rounded, color: W0.text2, size: 26)
                : WRound(Icons.download_rounded, tip: 'Download', size: 44, onTap: () => startDownload(context, m, v: v)),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_next.dart' show outVideos;
import '../../core/data/profile_data.dart';
import '../../core/data/watch_download_data.dart';
import '../../core/downloads/downloader.dart';
import '../../core/sources/failure.dart' show downloadNotReady;
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../channel_dialogs.dart' show tellUndo;
import 'watch_download_play.dart' show isDownloadStream;
import 'watch_episodes.dart' show seasonName;

// Where a download starts: a stream's right-click menu, the title page's key,
// an episode's menu and the player's More. ADR 0019.

const watchDownloadsPath = '/watch/downloads';

String _what(MetaPreview m, MetaVideo? v) => v?.season != null && v?.episode != null ? '${m.name} S${v!.season} E${v.episode}' : m.name;

/// Downloads film [m], or episode [v] of show [m], from [stream] when the
/// person chose one, and says what happened.
void startDownload(BuildContext context, MetaPreview m, {MetaVideo? v, WatchStream? stream}) {
  final s = context.storeOnce;
  if (s.kidsMode) return tellUndo(context, 'Kids profiles don\'t download.');
  if (stream != null && !canDownload(stream)) return tellUndo(context, downloadNotReady);
  final d = newDownload(m, v: v, stream: stream);
  if (s.downloadOf(d.type, d.id, d.videoId) case final had? when had.state != DownloadState.failed) {
    return _tell(context, had.done ? '${_what(m, v)} is already downloaded.' : '${_what(m, v)} is already on its way.');
  }
  Downloader.of(s).add(d, stream: stream);
  _tell(context, 'Downloading ${_what(m, v)}.');
}

void _tell(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(text, style: ts(14.5)),
      backgroundColor: Ink0.raised,
      behavior: SnackBarBehavior.floating,
      width: 460,
      action: SnackBarAction(label: 'Downloads', onPressed: () => GoRouter.maybeOf(context)?.push(watchDownloadsPath)),
    ),
  );
}

/// The episodes of [m] that are out, in order, optionally one season's and
/// only from [from] on. Specials only when that season is asked for.
List<MetaVideo> _episodes(Meta m, {int? season, MetaVideo? from}) {
  final out = outVideos(m.videos, DateTime.now().toUtc());
  final all = [
    for (final v in m.videos)
      if (out.contains(v.id) && v.season != null && v.episode != null && (season == null ? v.season! > 0 : v.season == season)) v,
  ]..sort((a, b) => a.season != b.season ? a.season!.compareTo(b.season!) : a.episode!.compareTo(b.episode!));
  if (from == null) return all;
  final at = all.indexWhere((v) => v.id == from.id);
  return at < 0 ? all : all.sublist(at);
}

/// Downloads [episodes] of [m], each from the stream Play would pick, the
/// first from [first] when the person chose it, and says how many were added.
void downloadEpisodes(BuildContext context, Meta m, List<MetaVideo> episodes, {required String what, WatchStream? first}) {
  final s = context.storeOnce;
  if (s.kidsMode) return tellUndo(context, 'Kids profiles don\'t download.');
  final dl = Downloader.of(s);
  var added = 0;
  for (final (i, v) in episodes.indexed) {
    final from = i == 0 ? first : null;
    if (dl.add(newDownload(m, v: v, stream: from), stream: from)) added++;
  }
  if (added == 0) return tellUndo(context, episodes.isEmpty ? 'There are no episodes out yet to download.' : 'Those episodes are already downloaded or on their way.');
  _tell(context, 'Downloading $added ${added == 1 ? 'episode' : 'episodes'} of $what.');
}

/// An episode's download items, for its right-click menu.
List<PopupMenuItem<VoidCallback>> episodeDownloadItems(BuildContext at, Meta m, MetaVideo v) {
  if (at.storeOnce.kidsMode || isTv) return const [];
  final rest = _episodes(m, season: v.season, from: v);
  return [
    PopupMenuItem(value: () => startDownload(at, m, v: v), child: const Text('Download')),
    if (rest.length > 1 && v.season != null)
      PopupMenuItem(value: () => downloadEpisodes(at, m, rest, what: '${m.name} ${seasonName(v.season!).toLowerCase()}'), child: Text('Download the rest of ${seasonName(v.season!).toLowerCase()}')),
  ];
}

/// The title page's download key: a film downloads, or shows it is kept or
/// on its way; a series offers the season in view or the whole show.
Widget titleDownloadKey(BuildContext context, Meta m, {ValueListenable<int?>? season, required double size}) {
  final s = context.store;
  if (s.kidsMode || isTv) return const SizedBox.shrink();
  if (m.type == 'movie' || m.videos.isEmpty) {
    final d = s.downloadOf(m.type, m.id, m.id);
    if (d != null && d.state != DownloadState.failed) {
      return WRound(d.done ? Icons.download_done_rounded : Icons.downloading_rounded, tip: d.done ? 'Downloaded' : 'Downloading', size: size, onTap: () => context.push(watchDownloadsPath));
    }
    return WRound(Icons.download_rounded, tip: 'Download', size: size, onTap: () => startDownload(context, m));
  }
  return Builder(
    builder: (at) => WRound(
      Icons.download_rounded,
      tip: 'Download',
      size: size,
      onTap: () async {
        final n = season?.value;
        final run = await showMenuBelow<VoidCallback>(at, [
          if (n != null) PopupMenuItem(value: () => downloadEpisodes(at, m, _episodes(m, season: n), what: '${m.name} ${seasonName(n).toLowerCase()}'), child: Text('Download ${seasonName(n).toLowerCase()}')),
          PopupMenuItem(value: () => downloadEpisodes(at, m, _episodes(m), what: m.name), child: const Text('Download every season')),
          PopupMenuItem(value: () => at.push(watchDownloadsPath), child: const Text('Open Downloads')),
        ]);
        if (run != null && at.mounted) run();
      },
    ),
  );
}

/// A stream's right-click menu: play it, or download it, and for an episode
/// the rest of its season too.
Future<void> watchStreamMenu(BuildContext at, MetaPreview m, WatchStream stream, {MetaVideo? v, Meta? full, required VoidCallback play}) async {
  final kids = at.storeOnce.kidsMode;
  final rest = full != null && v != null ? _episodes(full, season: v.season, from: v) : const <MetaVideo>[];
  final run = await showMenuBelow<VoidCallback>(at, [
    if (stream.playable) PopupMenuItem(value: play, child: const Text('Play')),
    // A file already on this PC only plays.
    if (!kids && !isTv && !isDownloadStream(stream)) ...[
      PopupMenuItem(value: () => startDownload(at, m, v: v, stream: stream), enabled: canDownload(stream), child: Text(canDownload(stream) ? 'Download' : 'Not ready to download')),
      if (rest.length > 1 && v?.season != null)
        PopupMenuItem(
          value: () => downloadEpisodes(at, full!, rest, what: '${m.name} ${seasonName(v.season!).toLowerCase()}', first: canDownload(stream) ? stream : null),
          child: Text('Download the rest of ${seasonName(v!.season!).toLowerCase()}'),
        ),
    ],
  ]);
  if (run != null && at.mounted) run();
}

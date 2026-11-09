import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_streams.dart' show StreamGroup;
import '../../core/addons/watch_subtitles.dart' show AddonSubtitle;
import '../../core/data/watch_download_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/downloads/downloader.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../channel_dialogs.dart' show tellUndo;
import 'watch_play_args.dart';

// Playing what is kept on this PC, with no internet. ADR 0019.

/// The title [d] is of, for the player and the title page.
MetaPreview downloadMeta(WatchDownload d) => MetaPreview(id: d.id, type: d.type, name: d.name, poster: d.poster, background: d.background, logo: d.logo, releaseInfo: d.year);

/// [d]'s file as a stream the player opens like any other. Its "link" is a
/// path on this PC, which holds no key.
WatchStream downloadStream(WatchDownload d) => parseStreams(
  {
    'streams': [
      {
        'name': 'On this PC',
        'description': d.fileName ?? d.name,
        'url': d.path,
        'behaviorHints': {'filename': ?d.fileName, 'videoSize': ?d.size},
      },
    ],
  },
  addonId: 0,
  addonName: 'Downloads',
).single;

/// The file kept for a film or episode, as a group the streams page lists
/// first, beside the addons' own. Null when none is kept, or its file is gone.
StreamGroup? downloadGroup(Store s, String type, String id, String videoId) {
  final d = s.keptDownload(type, id, videoId);
  if (d == null || d.path == null || !File(d.path!).existsSync()) return null;
  return StreamGroup(addonId: 0, addonName: 'Downloads', streams: [downloadStream(d)]);
}

/// True for a stream that is a file kept on this PC.
bool isDownloadStream(WatchStream s) => s.addonId == 0 && s.addonName == 'Downloads';

/// The subtitle files saved beside a downloaded file, `Title.en.srt` and the
/// like, as subtitles the player can list and turn on with no internet.
Future<List<AddonSubtitle>> savedSubtitles(WatchStream s) async {
  final path = s.url;
  if (!isDownloadStream(s) || path == null) return const [];
  final file = File(path);
  final stem = file.uri.pathSegments.last.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
  final found = <AddonSubtitle>[];
  try {
    await for (final f in file.parent.list()) {
      final name = f.uri.pathSegments.last;
      final m = RegExp(r'^(.*)\.([A-Za-z]{2,3})\.(srt|vtt)$').firstMatch(name);
      if (f is File && m != null && m[1] == stem) {
        found.add(AddonSubtitle(id: 'saved-${m[2]}', url: f.path, lang: m[2]!.toLowerCase(), addonId: 0, addonName: 'Downloads', label: 'Saved with the download'));
      }
    }
  } on FileSystemException {
    // A folder gone or locked has nothing to add.
  }
  return found;
}

/// Plays [d] from its file, from where it was left. False when the file is
/// gone, which also says so.
bool playDownload(BuildContext context, WatchDownload d) {
  final path = d.path;
  if (!d.done || path == null) return false;
  if (!File(path).existsSync()) {
    tellUndo(context, 'The file for ${d.name} is no longer in the download folder.');
    return false;
  }
  final at = context.storeOnce.watchProgress(d.type, d.id, videoId: d.videoId);
  unawaited(
    context.push(
      '/watch/play',
      extra: WatchPlayArgs(
        meta: downloadMeta(d),
        videoId: d.videoId,
        stream: downloadStream(d),
        label: d.isEpisode ? 'S${d.season} · E${d.episode}' : null,
        episodeTitle: d.episodeName,
        from: at == null || at.done || at.videoId != d.videoId ? null : Duration(milliseconds: at.posMs),
      ),
    ),
  );
  return true;
}

/// Opens [path]'s folder in File Explorer with the file picked. Tests swap it.
void Function(String path) showInFolder = (path) {
  if (!Platform.isWindows) return;
  unawaited(Process.start('explorer.exe', ['/select,', path]).then((_) {}, onError: (Object _) {}));
};

/// Asks Windows for a folder, with its own folder picker. Null when the
/// person cancels. Tests swap it.
Future<String?> Function() pickFolder = () async {
  if (!Platform.isWindows) return null;
  try {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-STA',
      '-Command',
      r"Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'Choose where Vesper saves downloads'; $d.ShowNewFolderButton = $true; $o = New-Object System.Windows.Forms.Form -Property @{TopMost = $true}; if ($d.ShowDialog($o) -eq 'OK') { $d.SelectedPath }",
    ]);
    final path = '${r.stdout}'.trim();
    return path.isEmpty ? null : path;
  } catch (_) {
    return null;
  }
};

/// Opens a folder in File Explorer. Tests swap it.
void Function(String path) openFolder = (path) {
  if (!Platform.isWindows) return;
  unawaited(Directory(path).create(recursive: true).then((_) => Process.start('explorer.exe', [path])).then((_) {}, onError: (Object _) {}));
};

/// Asks first, as the files go from this PC, then removes [all]. True when
/// the person said Delete.
Future<bool> askRemoveDownload(BuildContext context, List<WatchDownload> all, {required String what}) async {
  final kept = all.any((d) => d.done);
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Delete $what?', style: ts(20, w: FontWeight.w600)),
      content: Text(kept ? 'The ${all.length == 1 ? 'file is' : 'files are'} removed from this PC. You can download again any time.' : 'The download stops and what came so far is removed.', style: ts(15, c: Ink0.dim)),
      actions: [
        Action0('Cancel', onTap: () => Navigator.pop(c)),
        Action0('Delete', main: true, onTap: () => Navigator.pop(c, true)),
      ],
    ),
  );
  if (yes != true || !context.mounted) return false;
  final dl = Downloader.of(context.storeOnce);
  for (final d in all) {
    await dl.remove(d);
  }
  return true;
}

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../addons/streams.dart';
import '../addons/watch_subtitles.dart';
import '../data/player_prefs.dart' show ContentLanguage, contentLanguage, subtitleLanguagePref, wantedLanguage;
import '../data/watch_download_data.dart';
import '../store.dart';

// Subtitles from the person's addons, saved beside a finished download, so it
// plays with them offline. Best effort: a download is kept whatever happens
// here. A subtitle's link is never logged, kept or shown. ADR 0019.

/// Tier 2: how long the subtitle addons get to answer.
const downloadSubtitleWait = Duration(seconds: 15);

/// Saves one subtitle file per wanted language beside [d]: the person's
/// subtitle language, and English. Named `Title.en.srt`, as Plex reads it.
Future<void> saveDownloadSubtitles(Store s, WatchDownload d, WatchStream stream, http.Client Function() client) async {
  final path = d.path;
  if (path == null || s.closed) return;
  final stem = path.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
  final wanted = <ContentLanguage>[?wantedLanguage(s.pref(subtitleLanguagePref)), ?contentLanguage('en')];
  final langs = {for (final l in wanted) l.code: l}.values.toList();
  if (langs.isEmpty) return;
  final done = Completer<List<AddonSubtitle>>();
  var found = const <AddonSubtitle>[];
  unawaited(
    s
        .loadSubtitles(d.type, d.videoId, stream, (list, end) {
          found = list;
          if (end && !done.isCompleted) done.complete(list);
        })
        .catchError((Object _) {}),
  );
  final list = await done.future.timeout(downloadSubtitleWait, onTimeout: () => found);
  final c = client();
  try {
    for (final l in langs) {
      final sub = list.where((x) => languageOf(x.lang)?.code == l.code).firstOrNull;
      if (sub == null) continue;
      try {
        final res = await c.get(Uri.parse(sub.url)).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200 || res.bodyBytes.isEmpty) continue;
        final vtt = String.fromCharCodes(res.bodyBytes.take(16)).contains('WEBVTT');
        // Whole or not at all: written aside, then put in place.
        final target = '$stem.${l.code}.${vtt ? 'vtt' : 'srt'}';
        await (await File('$target.part').writeAsBytes(res.bodyBytes, flush: true)).rename(target);
      } catch (_) {
        // One language missing is fine. Never quoted: it could hold the link.
      }
    }
  } finally {
    c.close();
  }
}

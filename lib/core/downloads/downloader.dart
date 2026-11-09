import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../addons/streams.dart';
import '../addons/stremio.dart';
import '../addons/watch_streams.dart';
import '../data/addon_data.dart';
import '../data/watch_download_data.dart';
import '../data/watch_progress_data.dart' show watchDoneAt;
import '../db.dart' show activeProfile;
import '../sources/failure.dart';
import '../store.dart';
import 'download_names.dart';
import 'download_pick.dart';
import 'download_subtitles.dart';

// Downloads films and episodes in Movies & Shows, a few at a time, on to this
// PC. A stream's link holds the debrid key: it stays in memory, and after a
// restart the same file is found again through the addons. ADR 0019.

/// Settings, Movies & Shows: the folder, the sharpest a download takes, and
/// how many go at once.
const downloadFolderPref = 'watch.download.folder';
const downloadQualityPref = 'watch.download.quality';
const downloadMostPref = 'watch.download.most';

/// Settings: when a downloaded episode is watched, delete it and get the next.
const downloadSwapPref = 'watch.download.swap';

/// Tier 2: waits between tries when the connection drops. Tests shorten them.
List<Duration> downloadRetries = const [Duration(seconds: 3), Duration(seconds: 10), Duration(seconds: 30)];

/// Tier 2: how long the addons get to name the stream again after a restart.
const downloadFindWait = Duration(seconds: 25);

/// Room kept free on the drive beyond the file itself.
const downloadSpare = 512 * 1024 * 1024;

/// The http client downloads use. Tests put a fake here.
http.Client Function() downloadHttp = http.Client.new;

/// Free bytes on [folder]'s drive, or null when unknown. Tests put their own.
Future<int?> Function(String folder) downloadFreeSpace = _freeSpace;

Future<int?> _freeSpace(String folder) async {
  final drive = RegExp(r'^([A-Za-z]):').firstMatch(folder)?[1];
  if (!Platform.isWindows || drive == null) return null;
  try {
    final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', "[IO.DriveInfo]::new('$drive').AvailableFreeSpace"]).timeout(const Duration(seconds: 10));
    return int.tryParse('${r.stdout}'.trim());
  } catch (_) {
    return null;
  }
}

/// Whether [s] can download: a web link the service has ready. Never a torrent.
bool canDownload(WatchStream s) {
  final scheme = Uri.tryParse(s.url ?? '')?.scheme;
  return (scheme == 'https' || scheme == 'http') && !s.needsTorrent && !streamNotReady(s);
}

/// A new download of film [m], or of episode [v] of show [m], from [stream]
/// when the person chose one.
WatchDownload newDownload(MetaPreview m, {MetaVideo? v, WatchStream? stream}) => WatchDownload(
  type: m.type,
  id: m.id,
  videoId: v?.id ?? m.id,
  name: m.name,
  year: m.releaseInfo,
  poster: m.poster,
  background: m.background,
  logo: m.logo,
  season: v?.season,
  episode: v?.episode,
  episodeName: v?.title,
  thumb: v?.thumbnail,
  pick: stream == null ? null : jsonEncode(StreamPick.of(stream).toJson()),
  fileName: stream?.filename,
  quality: stream?.quality,
  size: stream?.sizeBytes,
);

enum _End { done, stopped, dropped, refused, cantWrite }

class _Job {
  _Job(this.profile);
  final int profile;
  WatchStream? stream;
  http.Client? client;
  bool stop = false;
  int got = 0;
  int? size;
  double speed = 0;
}

/// How a download in progress is going right now.
typedef DownloadLive = ({int got, int? size, double speed});

/// The downloads for one [Store]. Pages listen to it for progress; the
/// store's own change tells them when a download starts, stops or ends.
class Downloader extends ChangeNotifier {
  Downloader._(this.s) : _profile = activeProfile(s.db) {
    s.addListener(_storeChanged);
  }

  static final _all = Expando<Downloader>();

  /// The one downloader for [s].
  static Downloader of(Store s) => _all[s] ??= Downloader._(s);

  final Store s;
  final _jobs = <String, _Job>{};
  final _chosen = <String, WatchStream>{};
  int _profile;
  bool _started = false;

  static String keyOf(WatchDownload d) => '${d.type}|${d.id}|${d.videoId}';

  /// The folder files go in.
  String get root {
    final chosen = s.watchPref(downloadFolderPref)?.trim();
    return chosen == null || chosen.isEmpty ? defaultDownloadRoot() : chosen;
  }

  int get most => (int.tryParse(s.watchPref(downloadMostPref) ?? '') ?? 2).clamp(1, 3);

  /// How [d] is going, while it downloads.
  DownloadLive? liveOf(WatchDownload d) {
    final j = _jobs[keyOf(d)];
    return j == null ? null : (got: j.got, size: j.size ?? d.size, speed: j.speed);
  }

  /// Carries on with what was on its way when Vesper last closed.
  void start() {
    if (_started || s.closed) return;
    _started = true;
    _wake();
  }

  void _wake() {
    for (final d in s.downloads()) {
      if (d.state == DownloadState.downloading && !_jobs.containsKey(keyOf(d))) s.updateDownload(d, state: DownloadState.queued, tell: false);
    }
    _pump();
  }

  void _pump() {
    if (s.closed || !_started) return;
    for (final d in s.downloads()) {
      if (_jobs.length >= most) break;
      if (d.state == DownloadState.queued && !_jobs.containsKey(keyOf(d))) unawaited(_begin(d));
    }
  }

  // Another profile's downloads are in another database: what this one had
  // going stops where it is, and goes on when it is back.
  void _storeChanged() {
    if (s.closed) return;
    if (s.watchPref(downloadSwapPref) == '1') {
      _swapSoon?.cancel();
      _swapSoon = Timer(const Duration(seconds: 2), makeRoom);
    }
    final p = activeProfile(s.db);
    if (p == _profile) return;
    _profile = p;
    for (final j in _jobs.values) {
      j.stop = true;
      j.client?.close();
    }
    _jobs.clear();
    _chosen.clear();
    notifyListeners();
    if (_started) _wake();
  }

  Timer? _swapSoon;

  /// With "Make room as you watch" on: an episode watched since it was
  /// downloaded goes, and the show's next episode downloads in its place.
  /// An episode downloaded after it was watched, to see again, stays.
  void makeRoom() {
    if (s.closed || s.watchPref(downloadSwapPref) != '1') return;
    for (final d in s.downloads()) {
      if (!d.done || !d.isEpisode) continue;
      final w = s.sql('SELECT at FROM me.watch_progress WHERE type = ? AND id = ? AND video_id = ? AND pos_ms >= len_ms * ?', [d.type, d.id, d.videoId, watchDoneAt]).firstOrNull;
      if (w == null || (w['at'] as int) < (d.doneAt ?? 0)) continue;
      unawaited(remove(d));
      final next = s.sql('SELECT video_id FROM me.watch_up_next WHERE type = ? AND id = ? AND hidden = 0', [d.type, d.id]).firstOrNull?['video_id'] as String?;
      final se = next == null ? null : RegExp(r':(\d+):(\d+)$').firstMatch(next);
      if (next == null || next == d.videoId || se == null) continue;
      add(WatchDownload(type: d.type, id: d.id, videoId: next, name: d.name, year: d.year, poster: d.poster, background: d.background, logo: d.logo, season: int.parse(se[1]!), episode: int.parse(se[2]!)));
    }
  }

  /// Adds [d] to the line, playing from [stream] when the person chose it.
  /// False when it is kept or on its way already, or the stream can't download.
  bool add(WatchDownload d, {WatchStream? stream}) {
    if (stream != null && !canDownload(stream)) return false;
    if (!s.queueDownload(d)) return false;
    if (stream != null) _chosen[keyOf(d)] = stream;
    _started = true;
    _pump();
    return true;
  }

  /// Stops [d] where it is, to go on later.
  void pause(WatchDownload d) {
    _halt(d);
    final now = s.downloadOf(d.type, d.id, d.videoId);
    if (now != null && !now.done) s.updateDownload(now, state: DownloadState.paused);
  }

  /// Puts a paused or failed [d] back in line.
  void resume(WatchDownload d) {
    s.updateDownload(d, state: DownloadState.queued, clearProblem: true);
    _started = true;
    _pump();
  }

  /// Stops [d] and removes it and its file, and any folder left empty.
  Future<void> remove(WatchDownload d) async {
    _halt(d);
    _chosen.remove(keyOf(d));
    s.forgetDownload(d.type, d.id, d.videoId);
    final path = d.path;
    if (path != null) {
      final stem = path.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
      for (final f in [File(path), File('$path.part')]) {
        try {
          if (await f.exists()) await f.delete();
        } on FileSystemException {
          // In use or gone; Vesper forgets it either way.
        }
      }
      await _dropSubtitles(stem);
      await _dropEmpty(File(path).parent);
    }
    _pump();
  }

  Future<void> _dropSubtitles(String stem) async {
    final dir = Directory(File(stem).parent.path);
    final base = File(stem).uri.pathSegments.last;
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && name.startsWith('$base.') && name.endsWith('.srt')) {
        try {
          await f.delete();
        } on FileSystemException {
          // Left behind is harmless.
        }
      }
    }
  }

  // Empty folders up to, never including, the download folder itself.
  Future<void> _dropEmpty(Directory dir) async {
    final top = Directory(root).absolute.path.toLowerCase();
    var d = dir.absolute;
    while (d.path.toLowerCase() != top && d.path.toLowerCase().startsWith(top)) {
      try {
        if (!await d.exists() || !(await d.list().isEmpty)) return;
        await d.delete();
      } on FileSystemException {
        return;
      }
      d = d.parent;
    }
  }

  void _halt(WatchDownload d) {
    final j = _jobs.remove(keyOf(d));
    if (j == null) return;
    j.stop = true;
    j.client?.close();
    notifyListeners();
  }

  // A run still letting go of its file, after Pause, by download. Windows
  // won't let the next run open the file until it has.
  final _ending = <String, Future<void>>{};

  Future<void> _begin(WatchDownload d) async {
    final key = keyOf(d);
    final job = _jobs[key] = _Job(_profile);
    s.updateDownload(d, state: DownloadState.downloading, clearProblem: true);
    notifyListeners();
    final before = _ending[key];
    final run = Completer<void>();
    _ending[key] = run.future;
    try {
      if (before != null) await before;
      if (!_gone(job)) await _run(s.downloadOf(d.type, d.id, d.videoId) ?? d, job);
    } finally {
      run.complete();
      if (_ending[key] == run.future) _ending.remove(key);
      if (_jobs[key] == job) _jobs.remove(key);
      if (!s.closed) {
        notifyListeners();
        _pump();
      }
    }
  }

  bool _gone(_Job j) => j.stop || s.closed || j.profile != _profile;

  void _fail(WatchDownload d, _Job job, String why) {
    if (_gone(job)) return;
    s.updateDownload(d, state: DownloadState.failed, got: job.got, problem: why);
  }

  Future<void> _run(WatchDownload start, _Job job) async {
    var d = start;
    var drops = 0;
    var refusals = 0;
    var checked = false;
    while (!_gone(job)) {
      final stream = job.stream ??= _chosen[keyOf(d)] ?? await _find(d);
      if (_gone(job)) return;
      if (stream == null) return _fail(d, job, downloadNoStream);
      if (!canDownload(stream)) return _fail(d, job, downloadNotReady);
      if (d.path == null) {
        final stem = downloadStem(root, type: d.type, name: d.name, year: d.year, season: d.season, episode: d.episode, episodeName: d.episodeName);
        s.updateDownload(d, path: '$stem${videoExtension(stream.filename ?? stream.url)}', tell: false);
      }
      s.updateDownload(d, pick: jsonEncode(StreamPick.of(stream).toJson()), fileName: stream.filename, quality: stream.quality, size: d.size ?? stream.sizeBytes, tell: false);
      d = s.downloadOf(d.type, d.id, d.videoId) ?? d;
      if (!checked) {
        checked = true;
        final free = await downloadFreeSpace(root);
        final need = math.max(0, (d.size ?? 0) - d.got) + downloadSpare;
        if (_gone(job)) return;
        if (free != null && free < need) return _fail(d, job, downloadNoSpace);
      }
      switch (await _fetch(d, job, stream)) {
        case _End.done:
          return _finish(d, job);
        case _End.stopped:
          return;
        case _End.cantWrite:
          return _fail(d, job, downloadCantWrite);
        case _End.refused:
          // An old link: find the file again once, then give up.
          job.stream = null;
          _chosen.remove(keyOf(d));
          if (++refusals > 1) return _fail(d, job, downloadRefused);
        case _End.dropped:
          if (drops >= downloadRetries.length) return _fail(d, job, downloadDropped);
          await Future<void>.delayed(downloadRetries[drops++]);
      }
    }
  }

  /// The stream to download [d] from: the one chosen before if the addons
  /// still name it, else the smart pick (`smartDownloadStream`), or the one
  /// Play would start up to the quality the person chose in Settings.
  Future<WatchStream?> _find(WatchDownload d) async {
    var groups = const <StreamGroup>[];
    await s.loadStreams(d.type, d.videoId, (g) => groups = g).timeout(downloadFindWait, onTimeout: () {});
    final all = [for (final g in groups) ...g.streams];
    if (d.pick case final p?) {
      final pick = StreamPick.fromJson((jsonDecode(p) as Map).cast<String, Object?>());
      final same = pick.find(all);
      if (same != null && canDownload(same) && (d.size == null || same.sizeBytes == null || same.sizeBytes == d.size)) return same;
      // A part already on disk must go on from the same file.
      if (d.got > 0) return null;
    }
    final mine = StreamPrefs.read(s.watchPref);
    // Smart unless the person chose a quality: great picture, sensible size.
    final chosen = int.tryParse(s.watchPref(downloadQualityPref) ?? '');
    if (chosen == null) return smartDownloadStream(all, mine, can: canDownload, episode: d.isEpisode);
    final prefs = StreamPrefs(maxQuality: chosen, language: mine.language, skipCam: mine.skipCam, smaller: mine.smaller);
    return [for (final s in rankStreams(all, prefs: prefs)) if (s.instant && (s.quality ?? 0) <= chosen && canDownload(s) && !(prefs.skipCam && s.cam)) s].firstOrNull;
  }

  Future<_End> _fetch(WatchDownload d, _Job job, WatchStream stream) async {
    final part = File('${d.path}.part');
    final client = job.client = downloadHttp();
    try {
      await part.parent.create(recursive: true);
      var have = await part.exists() ? await part.length() : 0;
      final q = http.Request('GET', Uri.parse(stream.url!))..headers.addAll(stream.headers);
      if (have > 0) q.headers['range'] = 'bytes=$have-';
      final res = await client.send(q).timeout(const Duration(seconds: 30));
      if (res.statusCode == 416 && have > 0 && d.size != null && have >= d.size!) {
        await res.stream.drain<void>();
        job.got = have;
        return _End.done;
      }
      if (const {401, 403, 404, 410}.contains(res.statusCode)) {
        await res.stream.drain<void>();
        return _End.refused;
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.stream.drain<void>();
        return _End.dropped;
      }
      // A server that ignores the range sends the whole file again.
      if (res.statusCode == 200) have = 0;
      final total = _total(res, have) ?? d.size;
      job
        ..got = have
        ..size = total;
      if (total != null && total != d.size) s.updateDownload(d, size: total, tell: false);
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var mark = DateTime.now();
      var markGot = have;
      var saved = DateTime.now();
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
          if (_gone(job)) return _End.stopped;
          sink.add(chunk);
          job.got += chunk.length;
          final now = DateTime.now();
          final gap = now.difference(mark).inMilliseconds;
          if (gap >= 500) {
            final rate = (job.got - markGot) * 1000 / gap;
            job.speed = job.speed == 0 ? rate : job.speed * 0.7 + rate * 0.3;
            mark = now;
            markGot = job.got;
            notifyListeners();
          }
          if (now.difference(saved).inSeconds >= 2) {
            saved = now;
            await sink.flush();
            if (_gone(job)) return _End.stopped;
            s.updateDownload(d, got: job.got, tell: false);
          }
        }
      } finally {
        await sink.close();
      }
      if (_gone(job)) return _End.stopped;
      s.updateDownload(d, got: job.got, tell: false);
      return total != null && job.got < total ? _End.dropped : _End.done;
    } on FileSystemException {
      return _gone(job) ? _End.stopped : _End.cantWrite;
    } catch (_) {
      // A drop, a timeout, or the client closed by Pause. Never quoted: it
      // could hold the link.
      return _gone(job) ? _End.stopped : _End.dropped;
    } finally {
      client.close();
      job.client = null;
    }
  }

  static int? _total(http.StreamedResponse res, int have) {
    final range = res.headers['content-range'];
    final whole = range == null ? null : int.tryParse(range.split('/').last.trim());
    if (whole != null) return whole;
    final len = res.contentLength;
    return len == null ? null : len + (res.statusCode == 206 ? have : 0);
  }

  Future<void> _finish(WatchDownload d, _Job job) async {
    final path = d.path!;
    try {
      final whole = File(path);
      if (await whole.exists()) await whole.delete();
      await File('$path.part').rename(path);
    } on FileSystemException {
      return _fail(d, job, downloadCantWrite);
    }
    if (_gone(job)) return;
    _chosen.remove(keyOf(d));
    s.updateDownload(d, state: DownloadState.done, got: job.got, size: job.got, clearProblem: true);
    if (job.stream case final stream?) unawaited(saveDownloadSubtitles(s, d, stream, downloadHttp));
  }

  @override
  void dispose() {
    _swapSoon?.cancel();
    s.removeListener(_storeChanged);
    for (final j in _jobs.values) {
      j.stop = true;
      j.client?.close();
    }
    _jobs.clear();
    super.dispose();
  }
}

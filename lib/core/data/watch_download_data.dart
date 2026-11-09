import '../store.dart';
import 'addon_data.dart' show holdsAddonLink;
import 'profile_data.dart';

// A profile's downloads in Movies & Shows. The stream's link is never here: it
// holds the debrid key. ADR 0019.

/// Where a download is.
enum DownloadState {
  queued,
  downloading,
  paused,
  done,
  failed;

  static DownloadState of(Object? v) => values.where((s) => s.name == v).firstOrNull ?? DownloadState.failed;
}

/// One film or episode kept on this PC, or on its way.
class WatchDownload {
  const WatchDownload({
    required this.type,
    required this.id,
    required this.videoId,
    required this.name,
    this.year,
    this.poster,
    this.background,
    this.logo,
    this.season,
    this.episode,
    this.episodeName,
    this.thumb,
    this.pick,
    this.fileName,
    this.quality,
    this.size,
    this.got = 0,
    this.path,
    this.state = DownloadState.queued,
    this.problem,
    this.pos = 0,
    this.addedAt = 0,
    this.doneAt,
  });

  /// `movie` or `series`, and the film's or show's id.
  final String type;
  final String id;

  /// The film's id again, or the episode's.
  final String videoId;
  final String name;
  final String? year;
  final String? poster;
  final String? background;
  final String? logo;
  final int? season;
  final int? episode;
  final String? episodeName;
  final String? thumb;

  /// The stream chosen, as a `StreamPick` in JSON without its link, and the
  /// file's name, quality and size, so the same file is found again after a
  /// restart.
  final String? pick;
  final String? fileName;
  final int? quality;
  final int? size;

  /// Bytes on disk so far.
  final int got;

  /// The finished file's path, or where it is being written, without `.part`.
  final String? path;
  final DownloadState state;

  /// Why it stopped, in plain words.
  final String? problem;
  final double pos;
  final int addedAt;
  final int? doneAt;

  bool get isEpisode => type != 'movie' && season != null && episode != null;
  bool get done => state == DownloadState.done;

  /// "S2 E6", for an episode.
  String? get episodeLabel => isEpisode ? 'S$season E$episode' : null;

  /// How far, 0 to 1, when the size is known.
  double? get fraction => size == null || size! <= 0 ? null : (got / size!).clamp(0.0, 1.0);

  static WatchDownload fromRow(Map<String, Object?> r) => WatchDownload(
    type: r['type'] as String,
    id: r['id'] as String,
    videoId: r['video_id'] as String,
    name: r['name'] as String,
    year: r['year'] as String?,
    poster: r['poster'] as String?,
    background: r['background'] as String?,
    logo: r['logo'] as String?,
    season: r['season'] as int?,
    episode: r['episode'] as int?,
    episodeName: r['episode_name'] as String?,
    thumb: r['thumb'] as String?,
    pick: r['pick'] as String?,
    fileName: r['file_name'] as String?,
    quality: r['quality'] as int?,
    size: r['size'] as int?,
    got: r['got'] as int? ?? 0,
    path: r['path'] as String?,
    state: DownloadState.of(r['state']),
    problem: r['problem'] as String?,
    pos: (r['pos'] as num?)?.toDouble() ?? 0,
    addedAt: r['added_at'] as int? ?? 0,
    doneAt: r['done_at'] as int?,
  );
}

extension WatchDownloadData on Store {
  /// Puts [d] at the end of the line, or brings it back if it stopped. A film
  /// or episode already kept, or on its way, is left alone. Kids keep none.
  /// True when it was added.
  bool queueDownload(WatchDownload d) {
    if (kidsMode) return false;
    final had = downloadOf(d.type, d.id, d.videoId);
    if (had != null && had.state != DownloadState.failed) return false;
    String? art(String? u) => holdsAddonLink(u) ? null : u;
    final pos = (sql('SELECT max(pos) p FROM me.watch_download').first['p'] as num?)?.toDouble() ?? 0;
    db.execute(
      'INSERT OR REPLACE INTO me.watch_download (type, id, video_id, name, year, poster, background, logo, season, episode, episode_name, thumb, pick, file_name, quality, size, got, path, state, problem, pos, added_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?)',
      [
        d.type, d.id, d.videoId, d.name, d.year, art(d.poster), art(d.background), art(d.logo), d.season, d.episode, d.episodeName, art(d.thumb), //
        d.pick, d.fileName, d.quality, d.size, had?.got ?? 0, had?.path ?? d.path, DownloadState.queued.name, pos + 1, DateTime.now().millisecondsSinceEpoch,
      ],
    );
    changed();
    return true;
  }

  WatchDownload? downloadOf(String type, String id, String videoId) {
    final r = sql('SELECT * FROM me.watch_download WHERE type = ? AND id = ? AND video_id = ?', [type, id, videoId]).firstOrNull;
    return r == null ? null : WatchDownload.fromRow(r);
  }

  /// Every download, in line order: on their way first, then kept.
  List<WatchDownload> downloads() {
    if (kidsMode) return const [];
    return [for (final r in sql("SELECT * FROM me.watch_download ORDER BY state = 'done', pos, added_at")) WatchDownload.fromRow(r)];
  }

  /// The finished file for a film or episode, if one is kept.
  WatchDownload? keptDownload(String type, String id, String videoId) {
    final d = downloadOf(type, id, videoId);
    return d != null && d.done && d.path != null ? d : null;
  }

  /// Changes a download's facts as it goes. [tell] lets pages know; progress
  /// writes often and tells only now and then.
  void updateDownload(WatchDownload d, {DownloadState? state, int? got, int? size, String? path, String? fileName, String? pick, int? quality, String? problem, bool clearProblem = false, bool tell = true}) {
    final sets = <String>[];
    final args = <Object?>[];
    void put(String col, Object? v) {
      sets.add('$col = ?');
      args.add(v);
    }

    if (state != null) {
      put('state', state.name);
      if (state == DownloadState.done) put('done_at', DateTime.now().millisecondsSinceEpoch);
    }
    if (got != null) put('got', got);
    if (size != null) put('size', size);
    if (path != null) put('path', path);
    if (fileName != null) put('file_name', fileName);
    if (pick != null) put('pick', pick);
    if (quality != null) put('quality', quality);
    if (problem != null || clearProblem) put('problem', problem);
    if (sets.isEmpty) return;
    db.execute('UPDATE me.watch_download SET ${sets.join(', ')} WHERE type = ? AND id = ? AND video_id = ?', [...args, d.type, d.id, d.videoId]);
    if (tell) changed();
  }

  /// Forgets a download. The file itself is removed by the downloader.
  void forgetDownload(String type, String id, String videoId) {
    db.execute('DELETE FROM me.watch_download WHERE type = ? AND id = ? AND video_id = ?', [type, id, videoId]);
    changed();
  }
}

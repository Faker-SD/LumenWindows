import 'package:youtube_explode_dart/youtube_explode_dart.dart';

// A title's YouTube trailer as a link Vesper's own player plays, as Nuvio's
// (the owner, 2026-12-03): read from YouTube by youtube_explode_dart, no
// YouTube player. Only the picture is wanted (a hover card plays muted, the
// Trailer window turns the sound on for the film's own copy only), so a
// video-only MP4, the sharpest up to 720p (as the TV: a sharper one came slower than it played and
// stopped, 2026-12-21), else one with sound. See
// docs/SECURITY.md.

final _found = <String, (String, DateTime)>{};
final _sound = <String, String?>{};

/// Trailer [ytId]'s sound alone (an M4A), for its picture from [trailerLink]; null when none or not asked yet.
String? trailerSound(String ytId) => _sound[ytId];

/// Trailer [ytId]'s link, or null when YouTube gives none. Kept an hour.
Future<String?> trailerLink(String ytId) async {
  final had = _found[ytId];
  if (had != null && DateTime.now().difference(had.$2).inMinutes < 60) return had.$1;
  final yt = YoutubeExplode();
  try {
    final m = await yt.videos.streams.getManifest(ytId).timeout(const Duration(seconds: 12));
    final only = m.videoOnly.where((s) => s.container == StreamContainer.mp4 && s.videoResolution.height <= 720).toList()
      ..sort((a, b) => b.videoResolution.height - a.videoResolution.height);
    final link = only.isNotEmpty
        ? only.first.url.toString()
        : m.muxed.isNotEmpty
        ? m.muxed.withHighestBitrate().url.toString()
        : null;
    // the sound comes apart from a video-only picture: the best M4A, for the card's speaker
    final sound = only.isEmpty ? null : (m.audioOnly.where((s) => s.container == StreamContainer.mp4).toList()..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond))).firstOrNull?.url.toString();
    _sound[ytId] = sound;
    if (link != null) _found[ytId] = (link, DateTime.now());
    return link;
  } on Object {
    // a trailer YouTube won't give: the film's own moment instead, nothing said
    return null;
  } finally {
    yt.close();
  }
}

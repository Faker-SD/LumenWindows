import '../../core/engine.dart' show Engine;
import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';

/// What the Movies & Shows player opens with. The stream's link lives only in
/// memory, for this one playback.
class WatchPlayArgs {
  const WatchPlayArgs({required this.meta, required this.videoId, required this.stream, this.label, this.episodeTitle, this.streams = const [], this.from, this.warm});

  /// The title: a film, or the show an episode belongs to.
  final MetaPreview meta;

  /// The episode's id (such as tt123:1:2), or the film's own id.
  final String videoId;
  final WatchStream stream;

  /// Such as "S1 · E3", for an episode.
  final String? label;
  final String? episodeTitle;

  /// Every stream found, best first, for the Sources panel.
  final List<WatchStream> streams;

  /// Where to start, when resuming.
  final Duration? from;

  /// [stream] already playing in a game's preview, to carry on with.
  final Engine? warm;
}

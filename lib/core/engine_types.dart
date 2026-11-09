import 'dart:convert';

import 'data/play_data.dart';
import 'device.dart';

// What the engine works with, kept apart from it so engine.dart stays one thing.

enum BufferSize {
  small('Small', 32, 96, 16, 48),
  standard('Standard', 64, 256, 32, 96),
  large('Large', 256, 1024, 64, 192);

  const BufferSize(this.label, this._forwardMb, this._backMb, this._tvForwardMb, this._tvBackMb);
  final String label;
  final int _forwardMb;
  final int _backMb;

  // This buffer is memory, and a Fire TV stick has about 1 GB of it in all.
  final int _tvForwardMb;
  final int _tvBackMb;

  int get forwardMb => isTv ? _tvForwardMb : _forwardMb;
  int get backMb => isTv ? _tvBackMb : _backMb;

  /// Rewind time on a typical 8 Mbps HD stream.
  String get hint => 'About ${(backMb * 1048576 * 8 / 8e6 / 60).round()} min of rewind';

  static BufferSize named(String? name) => values.where((b) => b.name == name).firstOrNull ?? standard;
}

/// Where live playback stands against the broadcast.
class Rewind {
  const Rewind({this.ready = false, this.atLive = true, this.behind = Duration.zero, this.reach = Duration.zero});
  final bool ready;
  final bool atLive;

  /// How far behind the broadcast playback is.
  final Duration behind;

  /// The furthest back the buffer reaches, measured from the broadcast.
  final Duration reach;
}

/// The buffered range holding `pos`, in the player's own seconds.
(double, double)? cacheSpan(String json, double pos) {
  try {
    final ranges = (jsonDecode(json) as Map)['seekable-ranges'];
    if (ranges is! List || ranges.isEmpty) return null;
    (double, double)? last;
    for (final r in ranges.cast<Map>()) {
      final span = ((r['start'] as num).toDouble(), (r['end'] as num).toDouble());
      if (pos >= span.$1 - 0.5 && pos <= span.$2 + 0.5) return span;
      last = span;
    }
    return last;
  } catch (_) {
    return null;
  }
}

/// Master playlists read ahead of a channel change. Each is used once, within
/// [keep]. Variant URLs can carry a token, so they stay here in memory, unlogged.
class MasterCache {
  MasterCache({Future<HlsMaster?> Function(String url)? fetch, this.keep = const Duration(seconds: 45), DateTime Function()? clock}) : _fetch = fetch ?? fetchMaster, _clock = clock ?? DateTime.now;

  final Future<HlsMaster?> Function(String url) _fetch;
  final DateTime Function() _clock;
  final Duration keep;
  final _held = <String, (Future<HlsMaster?>, DateTime)>{};

  bool _good((Future<HlsMaster?>, DateTime) h) => _clock().difference(h.$2) < keep;

  /// Reads a master now, for a [read] that may follow. Also holds a miss: a
  /// playlist that is not a master costs a request on every zap otherwise.
  void warm(String url) {
    _held.removeWhere((_, h) => !_good(h));
    if (_held.containsKey(url) || _held.length >= 4) return;
    _held[url] = (_fetch(url), _clock());
  }

  /// A held reply, joining one still on its way. `fresh` always asks again.
  Future<HlsMaster?> read(String url, {bool fresh = false}) {
    final h = _held.remove(url);
    return !fresh && h != null && _good(h) ? h.$1 : _fetch(url);
  }
}

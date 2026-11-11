import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'knobs.dart';
import 'net/live_proxy.dart' show liveTvProxy;

// The libmpv build we ship can play but has no muxers, so `stream-record` turns
// itself off without an error. Saving the bytes the provider sends needs no
// muxer, no decoder and almost no CPU, and works the same on every platform.
//
// Stream URLs hold the password (rule 3), so this never logs or stores a URL.

const _triesBeforeDead = 6;
const _retryAfter = Duration(seconds: 2);
const _startWithin = Duration(seconds: 20);
const _liveSegmentsBack = 3;
const _flushEvery = 4 * 1048576;

/// What a media playlist lists right now.
class HlsMedia {
  HlsMedia(this.firstSequence, this.segments, this.target, {required this.ended, this.init, this.locked = false});
  final int firstSequence;
  final List<String> segments;
  final int target;
  final bool ended;

  /// The header fMP4 segments need ahead of them.
  final String? init;

  /// Encrypted segments, which can't be saved by copying them.
  final bool locked;
}

bool isMaster(String text) => text.contains('#EXT-X-STREAM-INF');

/// The highest-quality variant in a master playlist.
String? bestVariant(String text) {
  final lines = const LineSplitter().convert(text);
  String? best;
  var most = -1;
  for (var i = 0; i < lines.length - 1; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF')) continue;
    final rate = int.tryParse(RegExp(r'[:,]BANDWIDTH=(\d+)').firstMatch(lines[i])?.group(1) ?? '') ?? 0;
    final next = lines[i + 1].trim();
    if (rate > most && next.isNotEmpty && !next.startsWith('#')) {
      most = rate;
      best = next;
    }
  }
  return best;
}

HlsMedia parseMedia(String text) {
  var first = 0;
  var target = 6;
  var ended = false;
  var locked = false;
  String? init;
  final segments = <String>[];
  for (final raw in const LineSplitter().convert(text)) {
    final l = raw.trim();
    if (l.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
      first = int.tryParse(l.substring(22)) ?? 0;
    } else if (l.startsWith('#EXT-X-TARGETDURATION:')) {
      target = int.tryParse(l.substring(22)) ?? 6;
    } else if (l == '#EXT-X-ENDLIST') {
      ended = true;
    } else if (l.startsWith('#EXT-X-KEY:') && !l.contains('METHOD=NONE')) {
      locked = true;
    } else if (l.startsWith('#EXT-X-MAP:')) {
      init = RegExp(r'URI="([^"]+)"').firstMatch(l)?.group(1);
    } else if (l.isNotEmpty && !l.startsWith('#')) {
      segments.add(l);
    }
  }
  return HlsMedia(first, segments, target, ended: ended, init: init, locked: locked);
}

class _CannotSave implements Exception {}

/// Saves one live stream to a file until stopped. Plain streams are copied as
/// they arrive, and HLS is followed segment by segment. A dropped connection
/// reconnects and carries on in the same file, which MPEG-TS tolerates.
class StreamGrab {
  StreamGrab(String url, this.path) : _url = Uri.parse(url);
  final Uri _url;
  final String path;

  final _client = HttpClient()
    ..userAgent = agentOr('libmpv')
    ..findProxy = liveTvProxy;
  IOSink? _sink;
  Future<void>? _running;
  final _started = Completer<bool>();
  bool _stopping = false;

  /// True once the stream has gone for good.
  bool dead = false;

  /// True when something reached the file.
  bool wrote = false;

  /// Resolves when the first bytes arrive, or false if they never do.
  Future<bool> start() {
    _sink = File(path).openWrite(mode: FileMode.append);
    _running = _run();
    return _started.future.timeout(_startWithin, onTimeout: () => false);
  }

  Future<void> stop() async {
    _stopping = true;
    _client.close(force: true);
    await _running;
  }

  Future<void> _run() async {
    var fails = 0;
    while (!_stopping && !dead) {
      final before = _bytes;
      try {
        await _copy();
        // A finished playlist is the end of the stream, not a dropped connection.
        if (_ended) break;
      } on _CannotSave {
        break;
      } catch (_) {
        // A password-bearing URL can sit in this error, so it goes no further.
      }
      fails = _bytes > before ? 0 : fails + 1;
      if (fails >= _triesBeforeDead) break;
      if (!_stopping) await Future<void>.delayed(_retryAfter);
    }
    dead = true;
    if (!_started.isCompleted) _started.complete(false);
    await _sink?.flush();
    await _sink?.close();
  }

  bool _ended = false;
  int _bytes = 0;
  int _flushed = 0;

  void _keep(List<int> bytes) {
    _sink!.add(bytes);
    _bytes += bytes.length;
    wrote = true;
    if (!_started.isCompleted) _started.complete(true);
  }

  Future<HttpClientResponse> _get(Uri at) async {
    final res = await (await _client.getUrl(at)).close();
    if (res.statusCode >= 400) {
      await res.drain<void>();
      throw const HttpException('refused');
    }
    return res;
  }

  Future<String> _text(Uri at) async => (await _get(at)).transform(utf8.decoder).join();

  // The first bytes say what this is, since a link's name often doesn't.
  Future<void> _copy() async {
    final res = await _get(_url);
    final at = res.redirects.isEmpty ? _url : _url.resolveUri(res.redirects.last.location);
    var first = true;
    final head = <int>[];
    await for (final chunk in res) {
      if (_stopping) return;
      if (first) {
        first = false;
        if (utf8.decode(chunk.take(7).toList(), allowMalformed: true) == '#EXTM3U') {
          head.addAll(chunk);
          continue;
        }
      }
      if (head.isNotEmpty) {
        head.addAll(chunk);
      } else {
        _keep(chunk);
        // Waiting for the disk now and then keeps memory flat on a fast stream.
        if (_bytes - _flushed >= _flushEvery) {
          _flushed = _bytes;
          await _sink!.flush();
        }
      }
    }
    if (head.isNotEmpty) await _follow(at, utf8.decode(head, allowMalformed: true));
  }

  Future<void> _follow(Uri master, String text) async {
    var at = master;
    var body = text;
    if (isMaster(body)) {
      final variant = bestVariant(body);
      if (variant == null) throw _CannotSave();
      at = master.resolve(variant);
      body = await _text(at);
    }
    int? next;
    String? initDone;
    while (!_stopping) {
      final m = parseMedia(body);
      if (m.locked) throw _CannotSave();
      if (m.init != null && m.init != initDone) {
        await _segment(at.resolve(m.init!));
        initDone = m.init;
      }
      // Live starts near the edge. A finished stream is saved from the top.
      next ??= m.ended ? m.firstSequence : m.firstSequence + (m.segments.length - _liveSegmentsBack).clamp(0, m.segments.length);
      for (var i = 0; i < m.segments.length && !_stopping; i++) {
        final seq = m.firstSequence + i;
        if (seq < next!) continue;
        await _segment(at.resolve(m.segments[i]));
        next = seq + 1;
      }
      if (m.ended) {
        _ended = true;
        return;
      }
      await Future<void>.delayed(Duration(seconds: (m.target / 2).ceil().clamp(1, 6)));
      if (!_stopping) body = await _text(at);
    }
  }

  Future<void> _segment(Uri at) async {
    final res = await _get(at);
    await for (final chunk in res) {
      if (_stopping) return;
      _keep(chunk);
    }
    await _sink!.flush();
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'log.dart';
import 'net/live_proxy.dart' show liveTvProxy;

/// The last few minutes of a live channel, kept on disk in short pieces as the
/// bytes arrive, so a moment just watched can be saved as a clip. Each piece
/// remembers when it arrived; nothing here reads the video itself.
class ClipBuffer {
  ClipBuffer(this.dir, {this.keep = const Duration(minutes: 5, seconds: 30), this.pieceMs = 4000, int Function()? clockMs}) : _clock = clockMs ?? _wallMs;

  final String dir;

  /// How much is kept. A clip can be at most this long.
  final Duration keep;
  final int pieceMs;
  final int Function() _clock;
  final _pieces = <_Piece>[];
  IOSink? _sink;
  int _count = 0;
  bool _closed = false;

  static int _wallMs() => DateTime.now().millisecondsSinceEpoch;

  /// When the newest bytes arrived, or null before any.
  int? get newestAt => _pieces.isEmpty ? null : _pieces.last.end;

  /// How far back the kept bytes reach from now.
  Duration get reach => _pieces.isEmpty ? Duration.zero : Duration(milliseconds: _clock() - _pieces.first.start);

  void add(List<int> data) {
    if (_closed || data.isEmpty) return;
    final now = _clock();
    var piece = _pieces.isEmpty ? null : _pieces.last;
    if (piece == null || now - piece.start >= pieceMs) {
      if (piece != null) piece.written = _sink?.close() ?? Future<void>.value();
      Directory(dir).createSync(recursive: true);
      piece = _Piece(p.join(dir, 'piece-${_count++}.ts'), now);
      _pieces.add(piece);
      _sink = File(piece.path).openWrite();
      _prune(now);
    }
    _sink!.add(data);
    piece.end = now;
    piece.bytes += data.length;
  }

  void _prune(int now) {
    while (_pieces.length > 1 && now - _pieces[1].start > keep.inMilliseconds) {
      final old = _pieces.removeAt(0);
      // Windows won't delete a file still open, so this waits for its writing to finish.
      unawaited(old.written.then((_) => File(old.path).delete()).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  /// Writes what arrived between [fromMs] and [toMs] to [out], from the first
  /// whole MPEG-TS packet. Pieces are a few seconds long, so the clip runs to
  /// the pieces either side and never comes up short. False when nothing was
  /// kept for that time.
  Future<bool> save(int fromMs, int toMs, String out) async {
    await _sink?.flush();
    final chosen = [
      for (final piece in _pieces)
        if (piece.end >= fromMs && piece.start <= toMs && piece.bytes > 0) piece,
    ];
    if (chosen.isEmpty) return false;
    final sink = File(out).openWrite();
    var first = true;
    try {
      for (final piece in chosen) {
        var bytes = await File(piece.path).readAsBytes();
        if (first) {
          // A piece can begin partway through a packet. The clip starts at the next whole one.
          final at = firstPacket(bytes);
          if (at < 0) continue;
          bytes = Uint8List.sublistView(bytes, at);
          first = false;
        }
        sink.add(bytes);
      }
    } finally {
      await sink.close();
    }
    if (first) {
      await File(out).delete().catchError((Object _) => File(out));
      return false;
    }
    return true;
  }

  /// Deletes every piece. The buffer is only for the channel on screen.
  Future<void> close() async {
    _closed = true;
    await _sink?.close().catchError((Object _) {});
    _sink = null;
    _pieces.clear();
    try {
      await Directory(dir).delete(recursive: true);
    } catch (_) {}
  }
}

class _Piece {
  _Piece(this.path, this.start) : end = start;
  final String path;
  final int start;
  int end;
  int bytes = 0;

  /// Done once the piece's file is closed, and can be read whole or deleted.
  Future<void> written = Future<void>.value();
}

/// Where the first whole MPEG-TS packet starts: a sync byte with two more
/// following 188 bytes apart. -1 when there is none.
int firstPacket(List<int> b) {
  const size = 188;
  for (var i = 0; i + 2 * size < b.length && i < size; i++) {
    if (b[i] == 0x47 && b[i + size] == 0x47 && b[i + 2 * size] == 0x47) return i;
  }
  return -1;
}

/// Where every player keeps its clip buffer, one folder each, named for the
/// process first.
String get clipRoot => p.join(Directory.systemTemp.path, 'vesper-clips');

/// Clears the buffers earlier runs left behind. Vesper ends without waiting on
/// its players, so a buffer can outlive the copy that made it.
Future<void> sweepClipFolders({String? root, int? self}) async {
  final dir = Directory(root ?? clipRoot);
  final mine = '${self ?? pid}-';
  try {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      if (e is Directory && !p.basename(e.path).startsWith(mine)) await e.delete(recursive: true).catchError((Object _) => e);
    }
  } on FileSystemException {
    // Tidying never stops Vesper from starting.
  }
}

/// A relay on this device's own loopback that plays a live channel through
/// Vesper, so the last few minutes can be kept for clips. The player asks it
/// for a short local address that holds no link or password; the relay asks
/// the provider with the player's own headers, passes the stream on at the
/// player's pace, and keeps a copy in a [ClipBuffer]. Only one connection to
/// the provider is used, as before. A channel that turns out to be HLS is sent
/// straight to the provider instead, and has no clips.
class ClipRelay {
  ClipRelay(this.workDir, {HttpClient Function()? client}) : _client = client ?? _liveClient;

  static HttpClient _liveClient() => HttpClient()..findProxy = liveTvProxy;

  final String workDir;
  final HttpClient Function() _client;
  HttpServer? _server;
  _Route? _route;
  final _rng = Random.secure();

  /// The buffer of the channel playing through the relay, while there is one.
  ClipBuffer? get buffer => _route?.buffer;

  /// True when the channel playing can be clipped.
  bool get clippable => _route != null && !_route!.hls && (_route!.buffer.newestAt != null);

  /// A local address that plays [upstream] through the relay. Starts the
  /// relay the first time, and drops the channel before.
  Future<String> serve(String upstream) async {
    final server = _server ??= await _start();
    await _route?.buffer.close();
    final token = List.generate(16, (_) => _rng.nextInt(16).toRadixString(16)).join();
    _route = _Route(token, upstream, ClipBuffer(p.join(workDir, token)));
    return 'http://${InternetAddress.loopbackIPv4.address}:${server.port}/live/$token';
  }

  /// Ends the channel and deletes its buffer. The relay keeps listening.
  Future<void> drop() async {
    await _route?.buffer.close();
    _route = null;
  }

  Future<void> close() async {
    await drop();
    await _server?.close(force: true);
    _server = null;
  }

  Future<HttpServer> _start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen(_answer, onError: (Object _) {});
    return s;
  }

  // Headers that belong to one hop, never passed along.
  static const _hop = {'host', 'connection', 'keep-alive', 'proxy-connection', 'transfer-encoding', 'te', 'trailer', 'upgrade', 'accept-encoding'};

  Future<void> _answer(HttpRequest req) async {
    final r = _route;
    final res = req.response;
    final parts = req.uri.pathSegments;
    if (r == null || parts.length != 2 || parts[0] != 'live' || parts[1] != r.token) {
      res.statusCode = HttpStatus.notFound;
      await res.close().catchError((Object _) {});
      return;
    }
    if (r.hls) {
      await _sendAway(res, r.upstream);
      return;
    }
    // No user-agent of its own: the provider sees exactly what the player sent.
    final client = _client()
      ..autoUncompress = false
      ..userAgent = null
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final out = await client.getUrl(Uri.parse(r.upstream));
      req.headers.forEach((name, values) {
        if (_hop.contains(name.toLowerCase())) return;
        for (final v in values) {
          out.headers.add(name, v, preserveHeaderCase: true);
        }
      });
      out.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final up = await out.close();
      final type = up.headers.contentType?.mimeType ?? '';
      if (up.statusCode >= 300) {
        res.statusCode = up.statusCode;
        await up.drain<void>().catchError((Object _) {});
        await res.close().catchError((Object _) {});
        return;
      }
      if (type.contains('mpegurl')) {
        await up.drain<void>().catchError((Object _) {});
        r.hls = true;
        vlog.info('relay', 'This channel is HLS, so it plays directly and has no clips');
        await _sendAway(res, r.upstream);
        return;
      }
      res.statusCode = up.statusCode;
      res.headers.contentType = up.headers.contentType ?? ContentType('video', 'mp2t');
      res.bufferOutput = false;
      final buffer = r.buffer;
      var firstLook = true;
      // addStream waits on the player, so a paused player slows the provider rather than filling memory.
      await res.addStream(up.map((chunk) {
        if (firstLook) {
          firstLook = false;
          if (_looksLikePlaylist(chunk)) throw const _IsPlaylist();
        }
        if (identical(_route, r)) buffer.add(chunk);
        return chunk;
      }));
      await res.close();
    } on _IsPlaylist {
      r.hls = true;
      vlog.info('relay', 'This channel is HLS, so it plays directly and has no clips');
      await _sendAway(res, r.upstream);
    } catch (e) {
      // The player went away, or the provider did. The player reconnects as it always has.
      vlog.info('relay', 'A relayed stream ended: ${e.runtimeType}');
      try {
        await res.close();
      } catch (_) {}
    } finally {
      client.close(force: true);
    }
  }

  static bool _looksLikePlaylist(List<int> b) => b.length >= 7 && String.fromCharCodes(b.take(7)) == '#EXTM3U';

  Future<void> _sendAway(HttpResponse res, String upstream) async {
    try {
      res.statusCode = HttpStatus.found;
      res.headers.set(HttpHeaders.locationHeader, upstream);
      await res.close();
    } catch (_) {}
  }
}

class _IsPlaylist implements Exception {
  const _IsPlaylist();
}

class _Route {
  _Route(this.token, this.upstream, this.buffer);
  final String token;
  final String upstream;
  final ClipBuffer buffer;
  bool hls = false;
}

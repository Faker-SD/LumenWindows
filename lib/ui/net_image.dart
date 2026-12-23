import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show Directory, File, FileSystemException, HandshakeException, HttpClient, HttpException, HttpOverrides, HttpStatus, SocketException, TlsException;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/log.dart';

// Addresses that just failed, when each may be tried again, and whether its
// site said it has no such picture. A failed image is not kept by the image
// cache, so without a pause every new tile would ask the server again. It is
// only a pause: one bad moment on the network must not cost a logo for the
// rest of the session.
final _dead = <String, ({DateTime until, bool gone})>{};
const _tryAgainAfter = Duration(seconds: 45);

/// Notes that an image failed. [gone] when its site has no such picture. [now] is for tests.
void artFailed(String url, {bool gone = false, DateTime? now}) => _dead[url] = (until: (now ?? DateTime.now()).add(_tryAgainAfter), gone: gone);

({Duration left, bool gone})? _resting(String url, {DateTime? now}) {
  final d = _dead[url];
  if (d == null) return null;
  final left = d.until.difference(now ?? DateTime.now());
  if (left > Duration.zero) return (left: left, gone: d.gone);
  _dead.remove(url);
  return null;
}

/// A web address for a picture, or null for blank or local ones.
String? webArt(String? raw) {
  final u = raw?.trim();
  return u != null && (u.startsWith('http://') || u.startsWith('https://')) ? u : null;
}

/// A usable image address, or null for blank, local or resting ones.
String? artUrl(String? raw, {DateTime? now}) {
  final u = webArt(raw);
  return u == null || _resting(u, now: now) != null ? null : u;
}

// Logos whose site's certificate failed, by their own address. Many logo hosts
// let a certificate lapse while still serving the same files over http, so a
// logo is fetched that way instead for the rest of the session. A logo carries
// no login, and nothing but the picture comes back.
final _plain = <String>{};

// Sites that dropped connections this run, asked a couple at a time.
final _strained = <String>{};
final _gates = <String, _Gate>{};

/// Lets [most] through at once; the rest wait their turn.
class _Gate {
  _Gate(this.most);
  final int most;
  int _in = 0;
  final _queue = <Completer<void>>[];
  Future<void> enter() {
    if (_in < most) {
      _in++;
      return Future.value();
    }
    final c = Completer<void>();
    _queue.add(c);
    return c.future;
  }

  void leave() {
    if (_queue.isNotEmpty) {
      _queue.removeAt(0).complete();
    } else {
      _in--;
    }
  }
}

// Sites already named in the log as failing, this run.
final _hostsTold = <String>{};

String _over(String url) => _plain.contains(url) && url.startsWith('https://') ? 'http://${url.substring(8)}' : url;

// One set of connections for every picture, a few at a time to each site.
// Asked for all at once, the hundreds of crests on Sports made Windows give
// up on more than half the connections after 21 seconds; six at a time loads
// every one of them in about four.
HttpClient? _client;
HttpOverrides? _clientFor;
HttpClient get _http {
  final o = HttpOverrides.current;
  if (_client == null || !identical(o, _clientFor)) {
    _clientFor = o;
    // Some picture sites behind Cloudflare turn away Dart's own name, so
    // posters from those addons never came (the owner's report, 2026-11-10).
    _client = HttpClient()
      ..maxConnectionsPerHost = 6
      // Poster sites that draw each picture as it is asked for are slow to
      // take a connection when busy, and drop ones kept idle.
      ..connectionTimeout = const Duration(seconds: 25);
    try {
      _client!.idleTimeout = const Duration(seconds: 5);
      _client!.userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36 Lumen';
    } on Object {
      // A test's stand-in client has no name to set.
    }
  }
  return _client!;
}

/// Where pictures are kept between runs, so posters show at once at the next
/// launch instead of coming down again (the owner's report, 2026-11-09). Set
/// by main.dart on a PC; null keeps them in memory only. A file is named by a
/// hash of its address, never the address, which can carry an addon's key.
String? netImageDir;

/// Whether [url] is already kept on this computer, so it shows at once.
bool netImageKept(String url) => _kept(url)?.existsSync() ?? false;

File? _kept(String url) => netImageDir == null ? null : File('$netImageDir/${sha1.convert(utf8.encode(url))}');

/// Keeps the folder under [mb]: files unused for 30 days go, then the oldest.
Future<void> trimNetImages({int mb = 400}) async {
  final dir = netImageDir == null ? null : Directory(netImageDir!);
  if (dir == null || !dir.existsSync()) return;
  try {
    final files = [for (final f in dir.listSync()) if (f is File) (f, f.statSync())]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    final old = DateTime.now().subtract(const Duration(days: 30));
    var total = 0;
    for (final (f, st) in files) {
      total += st.size;
      if (st.modified.isBefore(old) || total > mb * 1048576) f.deleteSync();
    }
  } on FileSystemException {
    // Trimming is only tidying.
  }
}

// A site that takes its connection and then sends nothing would hold one of
// those six for good, and every other picture from that site behind it.
const _slowest = Duration(seconds: 20);

/// What came back was not a picture Vesper can draw: an SVG or a web page, say.
class _NotAPicture implements Exception {
  const _NotAPicture(this.svg);
  final bool svg;
}

class _Picture extends ImageProvider<_Picture> {
  const _Picture(this.url, {this.still = false});
  final String url;

  /// An animation's first picture alone, standing still.
  final bool still;

  @override
  Future<_Picture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: still ? _load(key, decode).then(_FirstFrame.new) : _load(key, decode), scale: 1);

  Future<ui.Codec> _load(_Picture key, ImageDecoderCallback decode) async {
    final kept = _kept(url);
    if (kept != null && kept.existsSync()) {
      try {
        return await decode(await ui.ImmutableBuffer.fromUint8List(await kept.readAsBytes()));
      } catch (_) {
        // A file cut short or spoiled: fetched again below.
        try {
          kept.deleteSync();
        } on FileSystemException {/**/}
      }
    }
    final host = Uri.tryParse(url)?.host ?? '';
    final gate = _strained.contains(host) ? (_gates[host] ??= _Gate(3)) : null;
    await gate?.enter();
    try {
      final asked = await _http.getUrl(Uri.parse(url));
      final stop = Timer(_slowest, asked.abort);
      try {
        final got = await asked.close();
        if (got.statusCode != HttpStatus.ok) {
          await got.drain<void>();
          throw NetworkImageLoadException(statusCode: got.statusCode, uri: Uri.parse(url));
        }
        final bytes = await consolidateHttpClientResponseBytes(got);
        try {
          final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
          if (kept != null) unawaited(kept.parent.create(recursive: true).then((_) => kept.writeAsBytes(bytes, flush: false)).then((_) {}, onError: (Object _) {}));
          return codec;
        } catch (_) {
          throw _NotAPicture(String.fromCharCodes(bytes.take(400)).contains('<svg'));
        }
      } finally {
        stop.cancel();
      }
    } catch (e) {
      // A site that drops connections is asked two at a time from now on
      // (BingerAI's rating posters, the owner's report, 2026-11-10).
      if (e is SocketException || e is HttpException) _strained.add(host);
      // So the next try asks the site again, rather than getting this failure back.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    } finally {
      gate?.leave();
    }
  }

  @override
  bool operator ==(Object other) => other is _Picture && other.url == url && other.still == still;
  @override
  int get hashCode => Object.hash(url, still);
}

/// An animation as its first picture, which never moves on (a collection folder's, the owner, 2026-12-22).
class _FirstFrame implements ui.Codec {
  _FirstFrame(this._all);
  final ui.Codec _all;
  Future<ui.FrameInfo>? _first;
  @override
  int get frameCount => 1;
  @override
  int get repetitionCount => 0;
  @override
  Future<ui.FrameInfo> getNextFrame() => _first ??= _all.getNextFrame();
  @override
  void dispose() => _all.dispose();
}

/// Starts loading a picture into memory, decoded [cacheWidth] across, so a
/// [NetImage] with the same address and width paints at once when it appears.
/// An address resting after a failure is left alone, and a failure is quiet.
void warmNetImage(BuildContext context, String url, {int? cacheWidth}) {
  if (_resting(url) != null) return;
  unawaited(precacheImage(ResizeImage.resizeIfNeeded(cacheWidth, null, _Picture(_over(url))), context, onError: (_, _) {}));
}

/// A picture from the network. A site whose certificate fails gets one more try
/// over http; anything else that fails shows [failed], and the address rests a
/// while before it is asked for again.
class NetImage extends StatefulWidget {
  const NetImage(this.url, {super.key, required this.failed, this.retrying, this.fit = BoxFit.cover, this.width, this.height, this.cacheWidth, this.frameBuilder, this.still = false, this.alignment = Alignment.center});
  final String url;

  /// An animation shown as its first picture, standing still.
  final bool still;
  final Widget failed;

  /// What shows while a failed connection waits to be tried again, when not
  /// [failed] itself: a poster keeps its name up until its own picture comes,
  /// and only takes a stand-in once every try is spent.
  final Widget? retrying;
  final BoxFit fit;

  /// Which part shows when [fit] crops: the top for a banner, so heads aren't cut off.
  final Alignment alignment;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final ImageFrameBuilder? frameBuilder;
  @override
  State<NetImage> createState() => _NetImageState();
}

// A picture whose connection failed is asked for again a few times, further
// apart each time, so a moment when the network was busy does not leave
// initials in place of logos until the page reopens.
const _retries = 5;
const _retryAfter = Duration(seconds: 15);

class _NetImageState extends State<NetImage> {
  late String _at;
  int _tries = 0;
  // Resting from an earlier failure, so [NetImage.failed] shows until it is tried again.
  bool _waiting = false;
  // A second go, so [NetImage.failed] stays while it loads rather than blinking to a blank.
  bool _again = false;
  bool _told = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _at = _over(widget.url);
    _tries = 0;
    _waiting = _again = _restGone = false;
    _timer?.cancel();
    final rest = _resting(widget.url);
    if (rest == null) return;
    _waiting = true;
    _restGone = rest.gone;
    // A site that said it has no such picture is not asked again from here. A
    // connection that failed is, once the rest is over.
    if (!rest.gone) {
      _timer = Timer(rest.left, () {
        if (!mounted) return;
        setState(() {
          _waiting = false;
          _again = true;
        });
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(NetImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _start();
  }

  Widget _failed(Object error) {
    if (_at.startsWith('https://') && (error is HandshakeException || error is TlsException)) {
      final asked = widget.url;
      _plain.add(asked);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.url == asked) setState(() => _at = _over(asked));
      });
      return widget.failed;
    }
    // an SVG drawing is drawn as one (the owner, 2026-12-22: a collection's streaming logos showed none)
    if (error is _NotAPicture && error.svg) {
      _svgs.add(_at);
      return _svg;
    }
    // A site that answered with an error (404, say) or with something that is
    // not a picture has nothing to give, so only a failed connection is tried again.
    final gone = error is NetworkImageLoadException || error is _NotAPicture;
    artFailed(widget.url, gone: gone);
    // Once a run for each site: which one, and what it said, never the address,
    // which can carry an addon's key.
    final host = Uri.tryParse(widget.url)?.host ?? '?';
    if (_hostsTold.add(host)) vlog.info('image', 'A picture from $host did not load (${error is NetworkImageLoadException ? 'it answered ${error.statusCode}' : error.runtimeType})');
    if (error is _NotAPicture && !_told) {
      _told = true;
      vlog.info('image', 'A logo address gave back something that is not a picture');
    }
    if (!gone && _tries < _retries && !(_timer?.isActive ?? false)) {
      vlog.info('image', 'A logo did not load (${error.runtimeType}); trying again');
      final asked = _at;
      _timer = Timer(_retryAfter * (_tries + 1), () {
        if (!mounted || _at != asked) return;
        setState(() {
          _tries++;
          _again = true;
        });
      });
    }
    return !gone && _tries < _retries ? (widget.retrying ?? widget.failed) : widget.failed;
  }

  // Waiting to try again: the stand-in for that, if there is one.
  bool _restGone = false;
  Widget get _meanwhile => _restGone ? widget.failed : (widget.retrying ?? widget.failed);

  static final _svgs = <String>{};
  Widget get _svg => SvgPicture.network(_at, fit: widget.fit, width: widget.width, height: widget.height, placeholderBuilder: (_) => _meanwhile, errorBuilder: (_, _, _) => widget.failed);

  @override
  Widget build(BuildContext context) {
    if (_svgs.contains(_at)) return _svg;
    if (_waiting) return _meanwhile;
    return Image(
      image: ResizeImage.resizeIfNeeded(widget.cacheWidth, null, _Picture(_at, still: widget.still)),
      // A new key on each try, so the image is asked for afresh.
      key: ValueKey(_tries),
      fit: widget.fit,
      alignment: widget.alignment,
      width: widget.width,
      height: widget.height,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) {
        if (frame != null) {
          _dead.remove(widget.url);
        } else if (_again) {
          return _meanwhile;
        }
        return widget.frameBuilder?.call(context, child, frame, sync) ?? child;
      },
      errorBuilder: (_, error, _) => _failed(error),
    );
  }
}

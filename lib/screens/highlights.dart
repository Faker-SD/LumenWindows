import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/highlights_data.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show TvBackScope, goOrPush, isTv;
import 'shortcuts_sheet.dart' show settingsJump;

/// Whether a finished game has a highlights card: any team game. Off Windows
/// the card only says where highlights play, see [highlightsPlayHere].
bool offersHighlights(Row0 g) => g['state'] == 'post' && (g['kind'] == null || g['kind'] == 'team');

/// Highlights play through WebView2 and open in Windows' own browser, so only
/// on Windows. Nothing from webview_windows is made anywhere else: an Android
/// or Samsung TV has neither, and no browser to hand a link to.
bool get highlightsPlayHere => Platform.isWindows;

/// The search for a game's highlights: both teams, home first for soccer,
/// and the competition. Only team names leave the device, and only on a press.
Uri highlightsSearch(Row0 g) {
  final (left, right) = sidesInOrder(g);
  final words = '${g[left] ?? ''} vs ${g[right] ?? ''} highlights ${g['league'] ?? ''}'.trim();
  return Uri.https('www.youtube.com', '/results', {'search_query': words});
}

/// Opens an address in the default browser, through Windows' own handler.
/// Anywhere else there is no browser to open, so it does nothing.
Future<void> openInBrowser(String url) async {
  if (!highlightsPlayHere) return;
  await Process.start('rundll32', ['url.dll,FileProtocolHandler', url]);
}

/// Beside a finished game's board. With the owner's YouTube key it plays the
/// first video the search finds, inside Vesper, or the browser when WebView2
/// is missing. Without a key it offers to add one, or the search on YouTube.
class HighlightsCard extends StatefulWidget {
  const HighlightsCard(this.g, {super.key});
  final Row0 g;
  @override
  State<HighlightsCard> createState() => _HighlightsCardState();
}

class _HighlightsCardState extends State<HighlightsCard> {
  bool _looking = false;

  /// YouTube has no highlights of this match yet.
  bool _none = false;

  /// The video playing in the card, once one is found.
  String? _playing;

  Row0 get g => widget.g;

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), width: 460));

  Future<void> _browser() async {
    try {
      await openInBrowser(highlightsSearch(g).toString());
    } catch (_) {
      if (mounted) _say('The browser did not open.');
    }
  }

  /// No YouTube key is saved, so the card offers to add one. Null until read.
  bool? _noKey;
  bool _seen = true;

  Future<void> _readKey() async {
    if (!highlightsPlayHere) return;
    final none = await context.storeOnce.youtubeKey() == null;
    if (mounted && none != _noKey) setState(() => _noKey = none);
  }

  // Back from Settings, a key just added is picked up. A TV opens Settings over
  // this page, and the ticker mode says when it is shown again.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final seen = TickerMode.valuesOf(context).enabled;
    if (_noKey == null || (seen && !_seen)) _readKey();
    _seen = seen;
  }

  void _addKey() {
    settingsJump.value = 'Sports';
    goOrPush(context, '/settings');
  }

  Future<void> _open() async {
    if (_looking || !highlightsPlayHere) return;
    final s = context.storeOnce;
    if (await s.youtubeKey() == null) {
      if (mounted) setState(() => _noKey = true);
      return;
    }
    setState(() => _looking = true);
    final ids = await s.matchHighlights(g);
    if (!mounted) return;
    setState(() {
      _looking = false;
      _none = ids.isEmpty;
      _left = ids.skip(1).toList();
      _playing = ids.firstOrNull;
    });
  }

  /// The other videos found, played in turn when one won't play here.
  List<String> _left = const [];

  void _blocked(String id) {
    context.storeOnce.highlightBlocked(id);
    if (_left.isNotEmpty) {
      setState(() {
        _playing = _left.first;
        _left = _left.skip(1).toList();
      });
      return;
    }
    // none plays here: YouTube itself has them
    setState(() => _playing = null);
    _say('These highlights play only on YouTube. Opening them there.');
    openInBrowser('https://www.youtube.com/watch?v=$id');
  }

  @override
  Widget build(BuildContext context) {
    final id = _playing;
    if (id != null) {
      return YouTubeInline(id, key: ValueKey(id), onClose: () => setState(() => _playing = null), onBlocked: () => _blocked(id));
    }
    final (left, right) = sidesInOrder(g);
    // Off Windows the card is only a note, so a remote does not stop on it.
    final here = highlightsPlayHere;
    // Without a key the card holds its own keys, so the card itself is not pressed.
    final ask = here && _noKey == true;
    return Card0(
      onTap: here && !ask ? _open : null,
      radius: 22,
      pad: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned.fill(child: CrestWash(g['${left}_logo'] as String?, g['${right}_logo'] as String?)),
          Positioned.fill(child: ColoredBox(color: Ink0.bg.withValues(alpha: 0.6))),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Left out beside the keys, so the card still fits at the preview's smallest size.
                  if (!ask) ...[
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: context.accent),
                      child: _looking
                          ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2.5, color: Ink0.bg))
                          : Icon(!here ? Icons.desktop_windows_rounded : (_none ? Icons.schedule_rounded : Icons.play_arrow_rounded), size: _none || !here ? 34 : 40, color: Ink0.bg),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Text(_none ? 'Not available yet' : 'Official highlights', style: ts(20, w: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(gameTitle(g), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(14, c: Ink0.dim)),
                  const SizedBox(height: 10),
                  Text(
                    !here
                        ? 'Highlights play in Lumen on a Windows PC. They are not available on this TV.'
                        : ask
                        ? 'Play highlights here with your own free YouTube key.'
                        : (_none ? 'The highlights of this match are not on YouTube yet. Try again a little later.' : 'From YouTube'),
                    textAlign: TextAlign.center,
                    style: ts(12.5, c: Ink0.faint),
                  ),
                  if (ask) ...[
                    const SizedBox(height: 14),
                    // A TV has no browser to open, so it offers only the key.
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        Action0('Add key', main: true, icon: Icons.key_rounded, onTap: _addKey),
                        if (!isTv) Action0('Open on YouTube', icon: Icons.open_in_new_rounded, onTap: _browser),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// YouTube's embedded player only plays for a page with a web address of its
// own, so the player sits in a small page Vesper writes once and serves to
// WebView2 under a local name. The page holds no data: it reads the video id
// from its own address and asks YouTube for that video, ads and all.
const _host = 'vesper-highlights.example';
const _page = '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
</head><body><script>
const v = new URLSearchParams(location.search).get('v') || '';
if (/^[A-Za-z0-9_-]{6,20}\$/.test(v)) {
  const f = document.createElement('iframe');
  f.id = 'yt';
  f.src = 'https://www.youtube.com/embed/' + v + '?autoplay=1&playsinline=1&rel=0&enablejsapi=1&origin=' + encodeURIComponent(location.origin);
  f.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen';
  f.allowFullscreen = true;
  f.referrerPolicy = 'strict-origin-when-cross-origin';
  document.body.appendChild(f);
  // a video its owner won't let play outside YouTube says so (101, 150, 153): Lumen plays the next one
  window.onYouTubeIframeAPIReady = function () {
    new YT.Player('yt', {events: {onError: function (e) {
      if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage({blocked: e.data});
    }}});
  };
  const s = document.createElement('script');
  s.src = 'https://www.youtube.com/iframe_api';
  document.head.appendChild(s);
}
</script></body></html>''';

Future<String> _pageFolder() async {
  final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'highlights'));
  await dir.create(recursive: true);
  await File(p.join(dir.path, 'player.html')).writeAsString(_page);
  return dir.path;
}

/// One video in the highlights card itself, at the preview's size, with
/// YouTube's own player. Close goes back to the card.
class YouTubeInline extends StatefulWidget {
  const YouTubeInline(this.id, {super.key, required this.onClose, this.onBlocked});
  final String id;
  final VoidCallback onClose;

  /// The video won't play here (its owner allows it on YouTube only): the next one, if there is one.
  final VoidCallback? onBlocked;
  @override
  State<YouTubeInline> createState() => YouTubeInlineState();
}

class YouTubeInlineState extends State<YouTubeInline> {
  // Only ever made on Windows: the card plays nothing anywhere else.
  final _web = WebviewController();
  bool _ready = false;
  StreamSubscription<bool>? _fullWatch;
  StreamSubscription<dynamic>? _said;

  // YouTube's full screen button only fills the web view, so while it is on the
  // web view moves over the whole window and the window goes full screen.
  OverlayEntry? _full;

  Future<void> _fullScreen(bool on) async {
    if (!mounted || on == (_full != null)) return;
    if (on) {
      final cover = OverlayEntry(builder: (_) => Positioned.fill(child: ColoredBox(color: Colors.black, child: Webview(_web))));
      _full = cover;
      Overlay.of(context, rootOverlay: true).insert(cover);
      setState(() {});
      await windowManager.setFullScreen(true);
    } else {
      _leaveFull();
      setState(() {});
    }
  }

  void _leaveFull() {
    _full?.remove();
    _full = null;
    unawaited(windowManager.setFullScreen(false));
  }

  String get _watch => 'https://www.youtube.com/watch?v=${widget.id}';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      // Windows 10 and 11 normally have WebView2; without it the browser plays it.
      if (await WebviewController.getWebViewVersion() == null) throw StateError('no web view');
      final folder = await _pageFolder();
      await _web.initialize();
      await _web.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await _web.setBackgroundColor(Colors.black);
      await _web.addVirtualHostNameMapping(_host, folder, WebviewHostResourceAccessKind.allow);
      _fullWatch = _web.containsFullScreenElementChanged.listen(_fullScreen);
      _said = _web.webMessage.listen((m) {
        if (m is Map && m['blocked'] != null && mounted) widget.onBlocked?.call();
      });
      await _web.loadUrl('https://$_host/player.html?v=${widget.id}');
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      widget.onClose();
      await openInBrowser(_watch);
    }
  }

  @override
  void dispose() {
    _fullWatch?.cancel();
    _said?.cancel();
    if (_full != null) _leaveFull();
    _web.dispose();
    super.dispose();
  }

  // With the TV layout on Windows, Back closes the video before it leaves the page.
  @override
  Widget build(BuildContext context) => TvBackScope(onBack: widget.onClose, child: _body());

  Widget _body() => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // In full screen the web view is drawn over the window instead.
          if (_full != null)
            const SizedBox.shrink()
          else if (_ready)
            Webview(_web)
          else
            const Center(child: CircularProgressIndicator()),
          Positioned(
            left: 10,
            top: 10,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassKey(Icons.close_rounded, size: 32, tip: 'Close', onTap: widget.onClose),
                const SizedBox(width: 8),
                GlassKey(Icons.open_in_new_rounded, size: 32, tip: 'Open in browser', onTap: () => openInBrowser(_watch)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

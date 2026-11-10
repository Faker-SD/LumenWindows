import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../ui/look.dart';

// An addon's own Configure page inside Vesper (the owner's ask, 2026-11-10),
// on Windows only, beside the browser key that was there before. The page is
// the addon's own; Vesper only listens for the link it hands out when the
// person saves (an Install button, a stremio:// link or a copied manifest
// link) and gives that back, so the addon is updated with no copy and paste.

// Watches for the link the page would hand to Stremio, and tells Vesper.
const _listen = r'''
(function () {
  const send = (u) => { try { window.chrome.webview.postMessage(String(u)); } catch (e) {} };
  const looks = (u) => typeof u === 'string' && (u.startsWith('stremio://') || /manifest\.json/i.test(u));
  document.addEventListener('click', (e) => {
    const a = e.target && e.target.closest ? e.target.closest('a') : null;
    if (a && looks(a.href)) { e.preventDefault(); send(a.href); }
  }, true);
  const open = window.open;
  window.open = function (u) { if (looks(u)) { send(u); return null; } return open.apply(this, arguments); };
  if (navigator.clipboard && navigator.clipboard.writeText) {
    const write = navigator.clipboard.writeText.bind(navigator.clipboard);
    navigator.clipboard.writeText = (t) => { if (looks(t)) send(t); return write(t); };
  }
})();
''';

/// The addon's link as Vesper keeps it: https, never stremio://.
String _asLink(String u) => u.startsWith('stremio://') ? 'https://${u.substring('stremio://'.length)}' : u;

/// Opens [page] in a window over Vesper; the new link once saved, else null.
Future<String?> configureInVesper(BuildContext context, String page, {required String name}) => showDialog<String>(
  context: context,
  barrierColor: Colors.black87,
  builder: (_) => _AddonWeb(page: page, name: name),
);

class _AddonWeb extends StatefulWidget {
  const _AddonWeb({required this.page, required this.name});
  final String page;
  final String name;
  @override
  State<_AddonWeb> createState() => _AddonWebState();
}

class _AddonWebState extends State<_AddonWeb> {
  final _web = WebviewController();
  final _subs = <StreamSubscription<dynamic>>[];
  bool _ready = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  void _got(Object? u) {
    final link = '$u';
    if (!mounted || !(link.startsWith('stremio://') || link.contains('manifest.json'))) return;
    Navigator.of(context).pop(_asLink(link));
  }

  Future<void> _start() async {
    try {
      if (await WebviewController.getWebViewVersion() == null) throw StateError('no web view');
      await _web.initialize();
      await _web.setPopupWindowPolicy(WebviewPopupWindowPolicy.sameWindow);
      await _web.addScriptToExecuteOnDocumentCreated(_listen);
      _subs
        ..add(_web.webMessage.listen(_got))
        ..add(_web.url.listen((u) => u.startsWith('stremio://') ? _got(u) : null));
      await _web.loadUrl(widget.page);
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _problem = 'This page could not open inside Vesper. Use Configure in browser instead.');
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_web.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: FractionallySizedBox(
      widthFactor: 0.86,
      heightFactor: 0.9,
      child: Material(
        color: Ink0.solid,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Configure ${widget.name}', style: ts(20, w: FontWeight.w700)),
                        Text('Change what you like, then press the page\'s own Install or Save: Vesper updates the addon by itself.', style: ts(13, c: Ink0.dim)),
                      ],
                    ),
                  ),
                  IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Expanded(
              child: _problem != null
                  ? Center(child: Text(_problem!, style: ts(15, c: Ink0.dim)))
                  : _ready
                  ? Webview(_web)
                  : const Center(child: CircularProgressIndicator()),
            ),
          ],
        ),
      ),
    ),
  );
}

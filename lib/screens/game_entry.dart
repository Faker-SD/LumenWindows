import 'dart:async';

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/addons/streams.dart';
import '../core/brain/addon_events.dart';
import '../core/data/sports_data.dart' show SportsData;
import '../core/db.dart';
import '../core/log.dart' show vlog;
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show isTv;
import '../ui/watch_look.dart';
import 'game.dart';
import 'game_addon_events.dart' show addonGamePlaying;
import 'game_addon_preview.dart';
import 'watch/watch_go.dart' show watchGoPath;
import 'watch/watch_loading.dart';
import 'watch/watch_play_args.dart';

/// [g]'s event from the first addon, in the person's order, that has something to play for it, with its streams; the
/// ones after it aren't waited for. Null when none does.
Future<(AddonEvent, List<WatchStream>)?> firstGameEvent(Store s, Row0 g) async {
  final parts = {
    for (final id in liveAddons(s))
      id: addonEventsFor(
        s,
        home: '${g['home'] ?? ''}',
        away: '${g['away'] ?? ''}',
        homeShort: '${g['home_short'] ?? ''}',
        awayShort: '${g['away_short'] ?? ''}',
        only: id,
        // a list some minutes old has the game just as well, and is read again behind it
        kept: const Duration(minutes: 10),
      ).catchError((Object _) => <AddonEvent>[]),
  };
  for (final part in parts.values) {
    for (final e in await part) {
      final l = await addonEventLinks(s, e);
      if (l.isNotEmpty) return (e, l);
    }
  }
  return null;
}

/// A game pressed. With Settings → Sports saying so, one being played goes straight into its first addon (the owner,
/// 2026-12-27, first on the TV, "me encantó"): Loading from the press itself, then the game; Back shows its page, the
/// game going on in the preview, or goes straight to where it was pressed when he set that. Back while it loads, or none in 12 seconds: its page. Any other game: its page.
class GameEntry extends StatefulWidget {
  const GameEntry({super.key, required this.id});
  final String id;
  @override
  State<GameEntry> createState() => _GameEntryState();
}

class _GameEntryState extends State<GameEntry> {
  bool _finding = false;
  Timer? _enough, _open;
  final _over = OverlayPortalController();
  final _focus = FocusNode();
  String _teams = '';

  @override
  void initState() {
    super.initState();
    final s = context.storeOnce;
    final g = s.game(widget.id);
    if (g == null || g['state'] != 'in' || !s.gameAddonAuto || liveAddons(s).isEmpty) return;
    _finding = true;
    _teams = '${g['home'] ?? ''} v ${g['away'] ?? ''}';
    _over.show();
    _enough = Timer(const Duration(seconds: 12), _page);
    unawaited(_find(s, g));
  }

  Future<void> _find(Store s, Row0 g) async {
    final took = Stopwatch()..start();
    (AddonEvent, List<WatchStream>)? got;
    try {
      got = await firstGameEvent(s, g);
    } on Object {
      // its page, as with none
    }
    if (!mounted || !_finding) return;
    if (got == null || !(ModalRoute.of(context)?.isCurrent ?? true)) return _page();
    _enough?.cancel();
    vlog.info('player', 'A game\'s first addon was found in ${took.elapsedMilliseconds} ms');
    final (e, l) = got;
    addonGamePlaying = (g: g, events: [e]);
    if (s.gameBackSports) {
      // Back skips the page: nothing kept for its preview, and it goes as the player does
      addonGoing = null;
      stopAddonPreview(widget.id);
      _open = Timer(const Duration(milliseconds: 900), _over.hide);
      await context.push('/watch/play', extra: WatchPlayArgs(meta: e.meta, videoId: e.meta.id, stream: l.first, streams: l));
      if (!mounted) return;
      return context.canPop() ? context.pop() : context.go('/sports');
    }
    addonGoing = (game: widget.id, event: e.meta.id, addon: e.addonName);
    keepAddonPreview(widget.id, e.addonName, l.first.url!, watchGoPath(e.meta.type, e.meta.id, from: e.addonId), meta: e.meta, streams: l);
    unawaited(context.push('/watch/play', extra: WatchPlayArgs(meta: e.meta, videoId: e.meta.id, stream: l.first, streams: l)));
    // the page is made once the game is over it
    _open = Timer(const Duration(milliseconds: 900), _page);
  }

  void _page() {
    if (!mounted || !_finding) return;
    _enough?.cancel();
    _open?.cancel();
    _over.hide();
    setState(() => _finding = false);
  }

  @override
  void dispose() {
    _enough?.cancel();
    _open?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_finding) return GameScreen(id: widget.id);
    // over the side menu too, as the player that comes in its place
    return OverlayPortal(
      controller: _over,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (_) => Positioned.fill(
        child: Listener(
          onPointerDown: (e) => e.buttons & kBackMouseButton != 0 ? _page() : null,
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): _page, const SingleActivator(LogicalKeyboardKey.goBack): _page},
            child: Focus(
              focusNode: _focus,
              autofocus: true,
              child: Material(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    WatchLoadingLayer(title: _teams, status: 'Opening the game'),
                    if (!isTv) Positioned(left: 56, top: 36, child: WRound(Icons.arrow_back_rounded, tip: 'Back (Esc)', size: 42, onTap: _page)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      child: const ColoredBox(color: Colors.black, child: SizedBox.expand()),
    );
  }
}

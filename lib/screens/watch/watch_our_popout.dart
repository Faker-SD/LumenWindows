import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;

import '../../core/engine.dart';
import '../popout.dart' show PopOutGuest, popOut;
import 'watch_play_args.dart';
import 'watch_player_deck.dart';
import 'watch_popout_keys.dart';

/// Our movies player in the pop-out (the owner's ask, 2026-11-10): the same
/// engine keeps playing in the small window over Vesper, with Movies & Shows'
/// own pop-out keys. Expand opens the full player again at the same place;
/// Close stops it. [onPlace] keeps Continue watching's place each time.
class OurPopOut extends ChangeNotifier implements PopOutGuest {
  OurPopOut(this._e, this._router, this.args, this.title, {required this.onPlace}) : _deck = EngineDeck.over(_e) {
    _deck.addListener(notifyListeners);
    _beat = Timer.periodic(const Duration(seconds: 10), (_) => _keep());
  }

  final Engine _e;
  final GoRouter _router;
  final EngineDeck _deck;
  final WatchPlayArgs args;
  final String title;
  final void Function(Duration pos, Duration len) onPlace;
  Timer? _beat;
  bool _gone = false;
  double _unmuted = 100;

  void _keep() {
    final st = _e.player.state;
    if (st.duration > Duration.zero) onPlace(st.position, st.duration);
  }

  @override
  Widget picture() => ColoredBox(color: Colors.black, child: _deck.view(const SubtitleViewConfiguration()));

  @override
  Widget controls({required VoidCallback expand, required VoidCallback close}) => WatchOutKeys(
    deck: _deck,
    also: this,
    title: () => title,
    onMute: () {
      if (_deck.volume > 0) {
        _unmuted = _deck.volume;
        unawaited(_deck.setVolume(0));
      } else {
        unawaited(_deck.setVolume(_unmuted));
      }
    },
    onToggle: () => unawaited(_deck.togglePlay()),
    onSeekBy: (d) => unawaited(_deck.seekBy(d)),
    onSeek: (d) => unawaited(_deck.seek(d)),
    onVolume: (v) => unawaited(_deck.setVolume(v.clamp(0, 100))),
    expand: expand,
    close: close,
  );

  @override
  void expand() {
    if (!identical(popOut.guest, this)) return;
    final at = _e.player.state.position;
    popOut.letGo();
    unawaited(_stop());
    _router.push('/watch/play', extra: WatchPlayArgs(meta: args.meta, videoId: args.videoId, stream: args.stream, label: args.label, episodeTitle: args.episodeTitle, streams: args.streams, from: at));
  }

  @override
  Future<void> close() async {
    if (identical(popOut.guest, this)) popOut.letGo();
    await _stop();
  }

  Future<void> _stop() async {
    if (_gone) return;
    _gone = true;
    _keep();
    _beat?.cancel();
    _deck.removeListener(notifyListeners);
    _deck.dispose();
    await _e.dispose();
  }
}

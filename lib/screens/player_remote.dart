import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/channel_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show tvMove;

/// What a key on the remote means in the player.
enum RemoteAct { channelUp, channelDown, rewind, forward, playPause, play, pause, stop, skipBack, skipAhead, guide, more, stats, lastChannel, subtitles, audio, record, shape }

/// Channel Up raises the number, and the arrow does what the Channel key does,
/// as on a cable box. On the desktop the arrow keys follow the list instead.
const channelUpStep = 1;

/// The list Channel + and - keep to, in words.
String withinName(ChannelView? v) {
  if (v == null || v.isAll) return 'All channels';
  if (v.starred) return 'Starred';
  if (v.recent) return 'Recently watched';
  return 'this group';
}

/// How far one press seeks. Holding the key speeds it up, because live rewind
/// and long films have nothing else to scrub with.
Duration seekStep(int held) => Duration(seconds: held < 8 ? 10 : (held < 24 ? 30 : 60));

/// What a key does, given what is on screen. OK and Back are not here: OK reaches
/// the player as an activation, and Back through the route, like everywhere else.
RemoteAct? remoteAct(LogicalKeyboardKey k, {required bool controls, required bool panel, required bool live, required bool repeat}) {
  // Always the same, wherever focus is.
  final fixed = switch (k) {
    LogicalKeyboardKey.channelUp => live ? RemoteAct.channelUp : null,
    LogicalKeyboardKey.channelDown => live ? RemoteAct.channelDown : null,
    LogicalKeyboardKey.mediaPlayPause => RemoteAct.playPause,
    LogicalKeyboardKey.mediaPlay => RemoteAct.play,
    LogicalKeyboardKey.mediaPause => RemoteAct.pause,
    LogicalKeyboardKey.mediaStop => RemoteAct.stop,
    LogicalKeyboardKey.mediaRewind => RemoteAct.rewind,
    LogicalKeyboardKey.mediaFastForward => RemoteAct.forward,
    LogicalKeyboardKey.mediaTrackNext => RemoteAct.skipAhead,
    LogicalKeyboardKey.mediaTrackPrevious => RemoteAct.skipBack,
    LogicalKeyboardKey.guide => live ? RemoteAct.guide : null,
    LogicalKeyboardKey.info => RemoteAct.stats,
    LogicalKeyboardKey.contextMenu => panel ? null : RemoteAct.more,
    // Keys some remotes have and others don't: Last or Recall, CC, Audio, Record, Zoom.
    LogicalKeyboardKey.mediaLast => live ? RemoteAct.lastChannel : null,
    LogicalKeyboardKey.closedCaptionToggle => RemoteAct.subtitles,
    LogicalKeyboardKey.mediaAudioTrack => RemoteAct.audio,
    LogicalKeyboardKey.mediaRecord => live ? RemoteAct.record : null,
    LogicalKeyboardKey.zoomToggle => RemoteAct.shape,
    _ => null,
  };
  if (fixed != null) {
    final seeks = fixed == RemoteAct.rewind || fixed == RemoteAct.forward;
    return repeat && !seeks ? null : fixed;
  }
  // With controls or a panel showing, the arrows belong to them.
  if (controls || panel) return null;
  return switch (k) {
    LogicalKeyboardKey.arrowUp => live && !repeat ? RemoteAct.channelUp : null,
    // Down brings the controls up first (the owner, 2026-11-11); see
    // _PlayerRemoteState._key for the second press.
    LogicalKeyboardKey.arrowDown => null,
    LogicalKeyboardKey.arrowLeft => RemoteAct.rewind,
    LogicalKeyboardKey.arrowRight => RemoteAct.forward,
    _ => null,
  };
}

/// The digit a key stands for, from either row of number keys.
int? remoteDigit(LogicalKeyboardKey k) {
  final top = k.keyId - LogicalKeyboardKey.digit0.keyId;
  if (top >= 0 && top <= 9) return top;
  final pad = k.keyId - LogicalKeyboardKey.numpad0.keyId;
  return pad >= 0 && pad <= 9 ? pad : null;
}

/// Puts the remote's keys in front of everything inside the player.
class PlayerRemote extends StatefulWidget {
  const PlayerRemote({super.key, required this.focusNode, required this.child, required this.controls, required this.panel, required this.live, required this.onAct, required this.onDigit, required this.onOk, required this.onAnyKey});
  final FocusNode focusNode;
  final Widget child;
  final bool controls;
  final bool panel;
  final bool live;
  final void Function(RemoteAct act, int held) onAct;
  final ValueChanged<int> onDigit;

  /// OK with nothing focused to press.
  final VoidCallback onOk;

  /// Any press at all, which keeps the controls up.
  final VoidCallback onAnyKey;
  @override
  State<PlayerRemote> createState() => _PlayerRemoteState();
}

class _PlayerRemoteState extends State<PlayerRemote> {
  int _held = 0;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.ignored;
    }
    widget.onAnyKey();
    final repeat = e is KeyRepeatEvent;
    _held = repeat ? _held + 1 : 0;
    final k = e.logicalKey;
    final digit = remoteDigit(k);
    if (digit != null && !widget.panel && widget.live) {
      if (!repeat) widget.onDigit(digit);
      return KeyEventResult.handled;
    }
    // Live, the first Down brings the controls up, and a Down with them up
    // moves down through them, then changes to the channel below once there is
    // nothing further down (the owner's Google TV, 2026-11-11).
    if (widget.live && !widget.panel && k == LogicalKeyboardKey.arrowDown) {
      if (repeat) return KeyEventResult.handled;
      if (!widget.controls) {
        widget.onOk();
        return KeyEventResult.handled;
      }
      final at = FocusManager.instance.primaryFocus;
      if (at != null && at != widget.focusNode && tvMove(at, TraversalDirection.down)) return KeyEventResult.handled;
      widget.onAct(RemoteAct.channelDown, 0);
      return KeyEventResult.handled;
    }
    final act = remoteAct(k, controls: widget.controls, panel: widget.panel, live: widget.live, repeat: repeat);
    // A film has no channels to change, so Up and Down bring the controls up instead.
    if (act == null && !repeat && !widget.live && !widget.controls && !widget.panel && (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown)) {
      widget.onOk();
      return KeyEventResult.handled;
    }
    if (act == null) return KeyEventResult.ignored;
    widget.onAct(act, _held);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
        widget.onOk();
        return null;
      }),
    },
    // Out of traversal: as big as the screen, it would be the next stop for every arrow.
    child: Focus(focusNode: widget.focusNode, autofocus: true, skipTraversal: true, onKeyEvent: _key, child: widget.child),
  );
}

/// The number being typed on the remote, over the picture.
class DigitBadge extends StatelessWidget {
  const DigitBadge(this.digits, {super.key});
  final String digits;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    decoration: ShapeDecoration(color: Ink0.bg.withValues(alpha: 0.86), shape: squircle(14)),
    child: Text(digits, style: ts(32, w: FontWeight.w600)),
  );
}

/// One button on the TV controls, with its name in words: from across a room
/// an icon alone is a guess, and nothing here hovers to explain itself.
class RemoteKey extends StatelessWidget {
  const RemoteKey(this.icon, this.label, this.onTap, {super.key, this.focusNode});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Card0(
      focusNode: focusNode,
      onTap: onTap,
      radius: 18,
      color: Ink0.raised,
      pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 21, color: Ink0.text),
          const SizedBox(width: 7),
          Text(label, style: ts(14.5, w: FontWeight.w500)),
        ],
      ),
    ),
  );
}

/// The row of keys on the TV controls: [start] on the left, [end] on the right.
/// While a game adds keys of its own the right side can run out of room, so it
/// scrolls with focus instead of running off the screen.
class RemoteKeyRow extends StatelessWidget {
  const RemoteKeyRow({super.key, required this.start, required this.end});
  final List<Widget> start;
  final List<Widget> end;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      ...start,
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(mainAxisSize: MainAxisSize.min, children: end)),
        ),
      ),
    ],
  );
}

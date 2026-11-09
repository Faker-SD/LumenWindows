import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/alert_data.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'player.dart' show PlayArgs;

const _noteWidth = 330.0;
const _noteLife = Duration(seconds: 8);

// Time to read it again after the pointer leaves.
const _noteLinger = Duration(seconds: 3);

/// Goes somewhere in the app. Passed in because this layer sits above the router.
typedef NoteOpen = void Function(String path, {Object? extra});

/// Floating notes above every screen, the full player included. It only opens
/// something when the user presses a button on a note.
class AlertLayer extends StatelessWidget {
  const AlertLayer({super.key, required this.open, required this.child, this.banner, this.bannerInset});
  final NoteOpen open;
  final Widget child;

  /// A line across the top, such as an update waiting. It behaves as a note:
  /// it never takes focus, and on a TV a long press of OK reaches it.
  final Widget? banner;

  /// Where the line runs on a PC, from the window's width: clear of the side
  /// panel on the left and the window's own buttons on the right.
  final EdgeInsets Function(double width)? bannerInset;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final hide = s.hideScores;
    final layer = Stack(
      children: [
        Positioned(
          top: isTv ? tvSafe.top : 48,
          right: isTv ? tvSafe.right : 16,
          width: _noteWidth,
          child: ListenableBuilder(
            listenable: s.alertBook,
            builder: (_, _) => Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final n in s.alertBook.shown) _Note(n, key: ValueKey(n.id), open: open, hide: hide && n.spoils),
                ],
              ),
            ),
          ),
        ),
        if (banner != null)
          if (isTv)
            // The notes stand at the top right too, so the line keeps clear of them.
            Positioned(top: tvSafe.top, left: tvSafe.left, right: tvSafe.right + _noteWidth + 16, child: Align(alignment: Alignment.topCenter, child: banner))
          else
            LayoutBuilder(
              builder: (_, box) {
                final inset = bannerInset?.call(box.maxWidth) ?? const EdgeInsets.symmetric(horizontal: 16);
                return Stack(children: [Positioned(top: 8, left: inset.left, right: inset.right, child: banner!)]);
              },
            ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        // A note never takes focus from what is on screen. A long press of OK goes to it.
        Positioned.fill(child: isTv ? FocusScope(node: tvNav.notes, child: layer) : layer),
      ],
    );
  }
}

class _Note extends StatefulWidget {
  const _Note(this.note, {super.key, required this.open, required this.hide});
  final AlertNote note;
  final NoteOpen open;

  /// Hide scores went on while this was up.
  final bool hide;
  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> {
  Timer? _life;
  Timer? _gone;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _stay(_noteLife);
  }

  @override
  void dispose() {
    _life?.cancel();
    _gone?.cancel();
    super.dispose();
  }

  void _stay(Duration d) {
    _life?.cancel();
    _life = Timer(d, _leave);
  }

  void _leave() {
    setState(() => _leaving = true);
    _gone = Timer(motion(context, glide), _close);
  }

  void _close() => context.storeOnce.alertBook.dismiss(widget.note.id);

  void _gameKey(String id) {
    final open = widget.open;
    _close();
    open('/game/${Uri.encodeComponent(id)}');
  }

  // Only ever reached by a press: a note never changes channel on its own.
  void _watch() {
    final id = widget.note.itemId;
    if (id == null) return _gameKey(widget.note.gameId!);
    final open = widget.open;
    _close();
    open('/play', extra: PlayArgs(channel: id));
  }

  String? _when() {
    final at = widget.note.startAt;
    if (at == null) return null;
    return '${at > nowS() ? 'Starts' : 'Started'} at ${clock(at)}';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hide) return const SizedBox.shrink();
    final n = widget.note;
    final lines = [?n.detail, ?_when()].join(', ');
    final canWatch = n.itemId != null || (n.gameId != null && !n.pick);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SlideIn(
        from: 24,
        child: AnimatedOpacity(
          opacity: _leaving ? 0 : 1,
          duration: motion(context, glide),
          curve: ease,
          child: MouseRegion(
            onEnter: (_) => _life?.cancel(),
            onExit: (_) {
              if (!_leaving) _stay(_noteLinger);
            },
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (on) {
                if (on) {
                  _life?.cancel();
                } else if (!_leaving) {
                  _stay(_noteLinger);
                }
              },
              child: Glass0(
              radius: 16,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600)),
                    if (lines.isNotEmpty) ...[const SizedBox(height: 2), Text(lines, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim))],
                    if (isTv) ...[const SizedBox(height: 2), Text('Hold OK to choose', style: ts(13, c: Ink0.faint))],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (canWatch) _NoteKey('Watch', _watch),
                        if (n.pick && n.gameId != null) _NoteKey('Pick', () => _gameKey(n.gameId!)),
                        _NoteKey('Dismiss', _close),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoteKey extends StatelessWidget {
  const _NoteKey(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6),
    child: Card0(
      onTap: onTap,
      radius: 13,
      color: Ink0.text.withValues(alpha: 0.12),
      hoverColor: Ink0.text.withValues(alpha: 0.2),
      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text(label, style: ts(13, w: FontWeight.w500)),
    ),
  );
}

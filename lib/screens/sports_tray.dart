import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// The most games Pick for Multi takes: as many as Multi holds here, which is
/// fewer on a TV, since each tile is a decoder.
int get multiMost => budget.multiTiles;

/// A game chosen for Multi, with the feed the brain would use for it.
class MultiPick {
  MultiPick(this.game, this.feed);
  final Row0 game;
  final Feed? feed;
}

/// The Sports page with its Pick for Multi tray, given while picking. A desktop
/// floats the tray over the page's foot. A TV puts it under the page, so a
/// focused game is never behind it, and Down past the last row reaches it.
class PickLayer extends StatefulWidget {
  const PickLayer({super.key, required this.child, this.tray});
  final Widget child;
  final Widget? tray;

  /// Takes a remote's focus to the tray: Open in Multi, or else a game in it.
  static void toTray(BuildContext context) => context.findAncestorStateOfType<_PickLayerState>()?._toTray();

  @override
  State<PickLayer> createState() => _PickLayerState();
}

class _PickLayerState extends State<PickLayer> {
  final _area = FocusNode(debugLabel: 'pick tray', canRequestFocus: false, skipTraversal: true);

  void _toTray() {
    final hit = tvStartIn(_area);
    if (hit != null) tvReveal(hit);
  }

  @override
  void dispose() {
    _area.dispose();
    super.dispose();
  }

  // Down from the last row goes to the tray even when nothing in it is
  // straight below. Any other move is the shell's, as usual.
  void _move(DirectionalFocusIntent i) {
    final at = FocusManager.instance.primaryFocus;
    if (widget.tray == null || i.direction != TraversalDirection.down || at == null) {
      Actions.maybeInvoke<DirectionalFocusIntent>(context, i);
      return;
    }
    if (tvMove(at, i.direction)) return;
    final c = at.context;
    if (c != null && tvScrollOn(c, i.direction)) return;
    _toTray();
  }

  @override
  Widget build(BuildContext context) {
    final tray = widget.tray == null ? null : Focus(focusNode: _area, child: widget.tray!);
    if (isTv) {
      return Column(
        children: [
          // Always there, so the page is not built again when picking starts.
          Expanded(
            child: Actions(
              actions: {
                DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
                  _move(i);
                  return null;
                }),
              },
              child: widget.child,
            ),
          ),
          if (tray != null) Padding(padding: const EdgeInsets.fromLTRB(28, 8, 28, 16), child: tray),
        ],
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        Positioned(
          left: 28,
          right: 28,
          bottom: 16,
          child: AnimatedSlide(offset: tray == null ? const Offset(0, 1.4) : Offset.zero, duration: const Duration(milliseconds: 240), curve: ease, child: tray ?? const SizedBox.shrink()),
        ),
      ],
    );
  }
}

/// A game card while picking. On a remote, holding OK on it, or the menu key,
/// goes down to the tray. Its shape stays the same either way, so a focused
/// game keeps its focus when picking starts or stops.
class PickHold extends StatelessWidget {
  const PickHold({super.key, required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  Widget build(BuildContext context) => !isTv
      ? child
      : Actions(
          actions: {
            if (on)
              TvMenuIntent: CallbackAction<TvMenuIntent>(onInvoke: (_) {
                PickLayer.toTray(context);
                return null;
              }),
          },
          child: child,
        );
}

class PickTray extends StatelessWidget {
  const PickTray(this.picks, {super.key, required this.onRemove, required this.onOpen});
  final List<MultiPick> picks;
  final void Function(Row0) onRemove;
  final VoidCallback onOpen;

  // A remote's focus stays in the tray while games are left in it.
  void _remove(BuildContext context, Row0 g) {
    onRemove(g);
    if (!isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) PickLayer.toTray(context);
    });
  }

  Widget _chip(BuildContext context, MultiPick p) {
    final g = p.game;
    final f = p.feed;
    return Container(
      width: 286,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: ShapeDecoration(color: Ink0.hover, shape: squircle(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(gameTitle(g, short: true), overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500)),
                Text(f == null ? 'No channel found' : '${f.title} · ${f.certainty}', overflow: TextOverflow.ellipsis, style: ts(12.5, c: f == null ? Ink0.faint : Ink0.dim)),
                if (f != null) Text(f.why, overflow: TextOverflow.ellipsis, style: ts(12, c: Ink0.faint)),
              ],
            ),
          ),
          IconButton(tooltip: 'Remove', onPressed: () => _remove(context, g), icon: const Icon(Icons.close_rounded, size: 17, color: Ink0.dim)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = picks.where((p) => p.feed != null).length;
    return Container(
      // A TV's note runs to three lines, so its tray is a little taller.
      height: isTv ? 104 : 98,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(18), shadows: [BoxShadow(color: Ink0.bg.withValues(alpha: 0.7), blurRadius: 30, offset: const Offset(0, 12))]),
      child: Row(
        children: [
          SizedBox(
            width: isTv ? 180 : 130,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${picks.length} of $multiMost games', style: ts(14.5, w: FontWeight.w500)),
                Text(isTv ? 'Each uses one connection. Hold OK on a game to come here.' : 'Each uses one connection', maxLines: isTv ? 3 : 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: picks.isEmpty
                ? Text(isTv ? 'Press OK on games to choose them. You will see the channel for each before anything opens.' : 'Choose games above. You will see the channel for each before anything opens.', style: ts(14, c: Ink0.dim))
                : Strip0.list(
                    builder: (c) => ListView.separated(
                      controller: c,
                      scrollDirection: Axis.horizontal,
                      itemCount: picks.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => _chip(context, picks[i]),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          // Where a remote lands when it comes down to the tray.
          TvStart(child: Action0('Open in Multi', main: true, icon: Icons.play_arrow_rounded, onTap: ready == 0 ? null : onOpen)),
        ],
      ),
    );
  }
}

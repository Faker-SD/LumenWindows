import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/engine.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// One channel in a Multi slot.
class MultiTile {
  MultiTile(this.engine, this.id, this.title, this.source, this.why);
  final Engine engine;
  final int source;
  String id;
  String title;

  /// Why the brain chose this channel, when it did.
  String? why;

  /// What the channel's guide has on now, when it has a guide.
  String? now;

  /// The live game on this tile, and when that was last worked out.
  String? gameId;
  DateTime? mappedAt;

  /// The moment being shown on this tile, for a few seconds.
  String? moment;

  /// True while the full player has this tile's stream. Nothing in Multi
  /// touches the engine meanwhile, so the player has it to itself.
  bool away = false;
}

/// Where a tile is drawn: in the grid, filling Multi, or small in the row under it.
enum TileSize { grid, big, thumb }

/// What a tile's keys and menu do. A null one is left out.
class TileActs {
  const TileActs({required this.sound, required this.mute, required this.level, required this.change, required this.close, required this.reload, required this.big, this.move, this.player, this.full, this.isFull = false});

  /// Plays the sound from this tile.
  final VoidCallback sound;

  /// Turns the sound tile's sound off, or back on.
  final VoidCallback mute;
  final ValueChanged<double> level;
  final VoidCallback change;
  final VoidCallback close;
  final VoidCallback reload;

  /// Fills Multi with this tile, or goes back to the grid from the big one.
  final VoidCallback big;

  /// Every tile over the whole screen, or back. Null where there is no such thing.
  final VoidCallback? full;
  final bool isFull;

  /// A remote can't drag, so a tile moves one slot at a time.
  final VoidCallback? move;

  /// Opens this tile's stream in the full player, as it plays.
  final VoidCallback? player;
}

const _twiceWithin = Duration(milliseconds: 300);

/// A tile: the picture, what it says over it, and on hover or focus its keys,
/// which fade out again after a moment, as the player's do.
class MultiTileView extends StatefulWidget {
  const MultiTileView({
    super.key,
    required this.title,
    required this.picture,
    required this.note,
    required this.acts,
    this.now,
    this.why,
    this.moment,
    this.loud = false,
    this.level = 100,
    this.size = TileSize.grid,
    this.stopped,
    this.hideAfter = const Duration(seconds: 3),
  });
  final String title;
  final String? now;
  final String? why;
  final String? moment;
  final bool loud;

  /// The sound tile's volume, 0 to 100.
  final double level;
  final Widget picture;

  /// What the stream says over the picture: opening, reconnecting, or why it stopped.
  final Widget note;
  final TileActs acts;
  final TileSize size;

  /// The provider turned this tile away, so OK on a remote removes it, as the tile says.
  final bool Function()? stopped;

  /// How long the keys stay after the mouse stops, or null for as long as it is over the tile.
  final Duration? hideAfter;

  @override
  State<MultiTileView> createState() => _MultiTileViewState();
}

class _MultiTileViewState extends State<MultiTileView> {
  final _tile = FocusNode(debugLabel: 'multi tile');
  final _firstKey = FocusNode(debugLabel: 'multi tile keys');
  bool _hover = false;
  bool _focused = false;
  bool _rim = false;
  String? _keyName;
  Timer? _hide;
  DateTime? _lastTap;

  bool get _small => widget.size == TileSize.thumb;
  bool get _shown => !_small && (isTv ? _focused : _hover);

  @override
  void dispose() {
    _hide?.cancel();
    _tile.dispose();
    _firstKey.dispose();
    super.dispose();
  }

  void _poke() {
    if (!_hover) setState(() => _hover = true);
    _hide?.cancel();
    final after = widget.hideAfter;
    if (after != null) _hide = Timer(after, () => mounted ? setState(() => _hover = false) : null);
  }

  void _leave() {
    _hide?.cancel();
    if (_hover) setState(() => _hover = false);
  }

  VoidCallback get _press => _small ? widget.acts.big : (isTv && (widget.stopped?.call() ?? false) ? widget.acts.close : widget.acts.sound);

  // Two clicks are counted here: a double tap detector would hold every single click back.
  void _tapped() {
    final now = DateTime.now();
    final last = _lastTap;
    _lastTap = now;
    _press();
    if (!_small && last != null && now.difference(last) < _twiceWithin) {
      _lastTap = null;
      widget.acts.big();
    }
  }

  List<PopupMenuEntry<VoidCallback>> get _items {
    final a = widget.acts;
    return [
      PopupMenuItem(value: a.change, child: const Text('Change channel')),
      PopupMenuItem(value: a.big, child: Text(widget.size == TileSize.big ? 'Back to the grid' : 'Fill Multi with this tile')),
      PopupMenuItem(value: a.reload, child: const Text('Reload')),
      if (a.player != null) PopupMenuItem(value: a.player, child: const Text('Open in the full player')),
      if (a.move != null && widget.size == TileSize.grid) PopupMenuItem(value: a.move, child: const Text('Move to the next spot')),
      PopupMenuItem(value: a.close, child: const Text('Close tile')),
    ];
  }

  Future<void> _menu([Offset? at]) async {
    final VoidCallback? run;
    if (at == null) {
      run = await showMenuBelow<VoidCallback>(context, _items);
    } else {
      final over = Overlay.of(context, rootOverlay: true).context.findRenderObject()! as RenderBox;
      final p = (context.findRenderObject()! as RenderBox).localToGlobal(at, ancestor: over);
      run = await showMenu<VoidCallback>(context: context, useRootNavigator: true, position: RelativeRect.fromLTRB(p.dx, p.dy, over.size.width - p.dx, over.size.height - p.dy), items: _items);
    }
    run?.call();
  }

  // Down from the tile goes into its keys, and Up from the keys comes back to it.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (!isTv || _small || e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && _tile.hasPrimaryFocus) {
      _firstKey.requestFocus();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp && _focused && !_tile.hasPrimaryFocus) {
      _tile.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final body = GestureDetector(
      onTap: _tapped,
      onSecondaryTapUp: _small ? null : (d) => _menu(d.localPosition),
      child: _frame(context),
    );
    if (!isTv) return MouseRegion(onEnter: (_) => _poke(), onHover: (_) => _poke(), onExit: (_) => _leave(), child: body);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      onFocusChange: (v) => setState(() {
        _focused = v;
        if (!v) _keyName = null;
      }),
      child: TvMenu(
        onMenu: _small ? widget.acts.big : _menu,
        child: FocusableActionDetector(
          focusNode: _tile,
          onShowFocusHighlight: (v) => setState(() => _rim = v),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _press())},
          child: AnimatedContainer(
            duration: quick,
            curve: ease,
            foregroundDecoration: ShapeDecoration(shape: squircle(16, side: BorderSide(color: _rim ? Ink0.text : Colors.transparent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside))),
            child: body,
          ),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context) {
    final shown = _shown;
    final fade = motion(context, quick);
    return Container(
      clipBehavior: isTv ? Clip.hardEdge : Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(_small ? 12 : 16), border: Border.all(color: widget.loud ? context.accent : Ink0.line, width: 2)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.picture,
          widget.note,
          // A soft lift of the frame, gone again in a few seconds.
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: widget.moment == null ? 0 : 1,
              duration: motion(context, glide),
              curve: ease,
              child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: context.accent.withValues(alpha: 0.7), width: 3))),
            ),
          ),
          if (widget.moment != null && !_small)
            Positioned(top: 10, left: 10, right: 10, child: Align(alignment: Alignment.topLeft, child: SlideIn(from: 0, child: _MomentNote(widget.moment!)))),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(child: AnimatedOpacity(opacity: shown ? 0 : 1, duration: fade, curve: ease, child: _restLine())),
          ),
          if (!_small) ...[
            IgnorePointer(child: AnimatedOpacity(opacity: shown ? 1 : 0, duration: fade, curve: ease, child: _info())),
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: IgnorePointer(
                ignoring: !shown,
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: fade,
                  curve: ease,
                  child: ExcludeFocus(excluding: !shown, child: _keys()),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // At rest: whose sound it is and what it is, small along the bottom.
  Widget _restLine() => Container(
    padding: EdgeInsets.fromLTRB(10, 4, 10, _small ? 3 : 5),
    color: Ink0.bg.withValues(alpha: 0.72),
    child: Row(
      children: [
        Icon(widget.loud && widget.level > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: _small ? 13 : 16, color: Ink0.text),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(_small ? 12 : 13.5, w: FontWeight.w500)),
              if (!_small && (widget.now ?? widget.why) != null) Text((widget.now ?? widget.why)!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: Ink0.dim)),
            ],
          ),
        ),
      ],
    ),
  );

  // With the keys up: the channel, what is on, and why the brain chose it, over a shade that keeps them readable.
  Widget _info() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Ink0.bg.withValues(alpha: 0.82), Ink0.bg.withValues(alpha: 0.1), Ink0.bg.withValues(alpha: 0.1), Ink0.bg.withValues(alpha: 0.82)],
        stops: const [0, 0.42, 0.6, 1],
      ),
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600)),
            if (widget.now != null) Text(widget.now!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.text)),
            if (widget.why != null) Text(widget.why!, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12, c: Ink0.dim)),
            if (isTv && _keyName != null) Text(_keyName!, maxLines: 1, style: ts(12.5, w: FontWeight.w500, c: context.accent)),
          ],
        ),
      ),
    ),
  );

  Widget _keys() {
    final a = widget.acts;
    final big = widget.size == TileSize.big;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _sound(),
          const SizedBox(width: 10),
          _TileKey(Icons.refresh_rounded, 'Reload this channel', a.reload, onFocus: _named),
          _TileKey(Icons.swap_horiz_rounded, 'Change channel', a.change, onFocus: _named),
          _TileKey(big ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, big ? 'Back to the grid (M)' : 'Fill Multi with this tile (M)', a.big, instant: true, onFocus: _named),
          if (a.full != null) _TileKey(a.isFull ? Icons.close_fullscreen_rounded : Icons.fit_screen_rounded, a.isFull ? 'Leave full screen (Esc)' : 'All tiles full screen (F)', a.full!, instant: true, onFocus: _named),
          if (a.player != null) _TileKey(Icons.open_in_full_rounded, 'Open in the full player', a.player!, onFocus: _named),
          if (isTv && a.move != null && !big) _TileKey(Icons.east_rounded, 'Move to the next spot', a.move!, onFocus: _named),
          _TileKey(Icons.close_rounded, 'Close tile', a.close, onFocus: _named),
        ],
      ),
    );
  }

  void _named(String name, bool on) {
    if (on) {
      setState(() => _keyName = name);
    } else if (_keyName == name) {
      setState(() => _keyName = null);
    }
  }

  // The sound says plainly whether it is on, and the sound tile gets a level.
  Widget _sound() {
    final a = widget.acts;
    final on = widget.loud && widget.level > 0;
    final icon = !on ? Icons.volume_off_rounded : (widget.level < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded);
    final key = _TileKey(icon, !widget.loud ? 'Play sound from this tile' : (on ? 'Mute' : 'Turn sound on'), widget.loud ? a.mute : a.sound, label: on ? 'Sound on' : 'Sound off', instant: true, node: _firstKey, onFocus: _named);
    if (isTv || !widget.loud) return key;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        key,
        SizedBox(
          width: 96,
          height: 30,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: const RoundSliderOverlayShape(overlayRadius: 12)),
            child: Slider(value: widget.level.clamp(0, 100), max: 100, onChanged: a.level),
          ),
        ),
      ],
    );
  }
}

class _TileKey extends StatelessWidget {
  const _TileKey(this.icon, this.tip, this.onTap, {this.label, this.instant = false, this.node, this.onFocus});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final String? label;

  /// For choosing, which answers on the press. Anything else waits for the release.
  final bool instant;
  final FocusNode? node;
  final void Function(String, bool)? onFocus;

  @override
  Widget build(BuildContext context) {
    final key = Card0(
      onTap: onTap,
      instant: instant,
      focusNode: node,
      onFocus: onFocus == null ? null : (v) => onFocus!(tip, v),
      radius: 10,
      color: Ink0.bg.withValues(alpha: 0.62),
      hoverColor: Ink0.raised,
      pad: EdgeInsets.symmetric(horizontal: label == null ? 7 : 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: Ink0.text),
          if (label != null) ...[const SizedBox(width: 6), Text(label!, style: ts(13, w: FontWeight.w500))],
        ],
      ),
    );
    return Padding(padding: const EdgeInsets.only(right: 6), child: isTv ? key : Tooltip(message: tip, child: key));
  }
}

class _MomentNote extends StatelessWidget {
  const _MomentNote(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: ShapeDecoration(color: Ink0.bg.withValues(alpha: 0.86), shape: squircle(10)),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w500)),
  );
}

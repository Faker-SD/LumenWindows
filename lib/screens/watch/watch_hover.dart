import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/data/addon_data.dart' show AddonData;
import '../../core/data/watch_look_data.dart' show watchHoverNext;
import '../../ui/look.dart';
import '../../ui/net_image.dart' show warmNetImage;
import '../../ui/strip_drag.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_hover_card.dart';
import 'watch_next.dart';
import 'watch_preview.dart';

/// A page of posters that open a hover card on a PC: Home, Search and See all.
/// Every poster under it reports the pointer here. Once the pointer rests on
/// one for the profile's hover time, the card grows over it and its
/// neighbours; leaving the card and the poster closes it, and so does
/// scrolling or another page coming over this one. On a TV it only keeps the
/// preview player while the page is open.
class WatchHoverHost extends StatefulWidget {
  const WatchHoverHost({super.key, required this.child, this.onOpen});
  final Widget child;

  /// Opens a title's page, when the page does more than open it.
  final ValueChanged<MetaPreview>? onOpen;

  /// The host over [c], for a poster to report the pointer. None on a TV.
  static WatchHoverHostState? maybeOf(BuildContext c) => isTv ? null : c.getInheritedWidgetOfExactType<_HoverScope>()?.host;

  @override
  State<WatchHoverHost> createState() => WatchHoverHostState();
}

class WatchHoverHostState extends State<WatchHoverHost> {
  ({MetaPreview m, Rect at, BuildContext poster})? _card;

  // A mouse drag that began on the card is moving the row under it.
  bool _dragging = false;
  Timer? _opening, _closing, _early;
  final _stack = GlobalKey();

  // The poster under the pointer, and the preview it started before its card.
  String? _on;
  int _earlyTurn = 0;

  @override
  void initState() {
    super.initState();
    watchPreviews.hold();
    // The addons' links come out of the keystore one at a time, so they are
    // read now rather than in a queue on the first hover.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.storeOnce.warmAddonLinks());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A page pushed over this one, such as a title or the player, closes the card.
    final live = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (!live) {
      _opening?.cancel();
      _closing?.cancel();
      _dropEarly(null);
      _card = null;
    }
  }

  @override
  void dispose() {
    _opening?.cancel();
    _closing?.cancel();
    _early?.cancel();
    watchPreviews.letGo();
    super.dispose();
  }

  /// The pointer came onto, or left, [m]'s poster at [poster].
  void near(MetaPreview m, BuildContext poster, bool on) {
    if (!on) {
      _opening?.cancel();
      if (_on == m.id) _dropEarly(m.id);
      return _closeSoon();
    }
    if (_dragging) return;
    if (_card?.m.id == m.id) return _closing?.cancel();
    _opening?.cancel();
    // The profile chooses how long, or no card at all, in Settings, Look.
    final chosen = wlook(context).hoverAfter;
    if (chosen == Duration.zero) return;
    // The first card waits; once one is open, the next comes quickly.
    final after = _card != null && chosen > watchHoverNext ? watchHoverNext : chosen;
    _dropEarly(null);
    _on = m.id;
    // What the card's preview needs is asked for now, and the preview itself
    // starts halfway through the wait, so it plays soon after the card grows.
    // Not when motion is turned down, as the card then plays no preview.
    if (!MediaQuery.disableAnimationsOf(context)) {
      warmPreview(context.storeOnce, m);
      _early = Timer(after ~/ 2, () => _playEarly(m));
    }
    // And the card's picture, so it opens on it rather than on a name.
    if (watchCardArt(m) case final art?) warmNetImage(context, art);
    _opening = Timer(after, () {
      final box = poster.mounted ? poster.findRenderObject() as RenderBox? : null;
      final page = _stack.currentContext?.findRenderObject() as RenderBox?;
      if (!mounted || box == null || page == null || !box.attached || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final at = Rect.fromPoints(box.localToGlobal(Offset.zero, ancestor: page), box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: page));
      _closing?.cancel();
      setState(() => _card = (m: m, at: at, poster: poster));
    });
  }

  Future<void> _playEarly(MetaPreview m) async {
    final turn = await askPreview(context.storeOnce, m, () => mounted && _on == m.id && (ModalRoute.of(context)?.isCurrent ?? true));
    if (turn != 0 && mounted && _on == m.id) _earlyTurn = turn;
  }

  // The pointer left [id]'s poster, or went to another. Its early preview
  // stops, unless its card is open, which now plays it.
  void _dropEarly(String? id) {
    _early?.cancel();
    if (_earlyTurn != 0 && (id == null || _card?.m.id != id)) watchPreviews.stop(_earlyTurn);
    _earlyTurn = 0;
    _on = null;
  }

  // Closes an open card a moment after the pointer leaves it and its poster.
  // Only the card: the pointer may already be resting on the next poster,
  // whose card is on its way.
  void _closeSoon() {
    _closing?.cancel();
    if (_card == null || _dragging) return;
    _closing = Timer(const Duration(milliseconds: 120), () {
      if (mounted && _card != null) setState(() => _card = null);
    });
  }

  /// Closes the card now, which stops its preview.
  void shut() {
    _opening?.cancel();
    _closing?.cancel();
    if (mounted && _card != null) setState(() => _card = null);
  }

  void _open(MetaPreview m) {
    shut();
    final open = widget.onOpen;
    open != null ? open(m) : context.push(watchTitlePath(m.type, m.id));
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return _HoverScope(
      host: this,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          if (!_dragging) shut();
          return false;
        },
        child: Stack(
          key: _stack,
          children: [
            widget.child,
            if (card != null)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: WatchCardSpot(card.at),
                  // A mouse drag on the card moves the row under it, as a drag
                  // on the poster would. The card hides meanwhile and closes after.
                  child: MouseDrag.over(
                    row: () => card.poster.mounted ? Scrollable.maybeOf(card.poster)?.position : null,
                    onStart: () => setState(() => _dragging = true),
                    onEnd: () {
                      _dragging = false;
                      shut();
                    },
                    child: Opacity(
                      opacity: _dragging ? 0 : 1,
                      child: WatchHoverCard(
                        card.m,
                        key: ValueKey('watch hover card ${card.m.id}'),
                        from: card.at.size,
                        onOpen: () => _open(card.m),
                        onLeave: shut,
                        onHover: (on) => on ? _closing?.cancel() : _closeSoon(),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HoverScope extends InheritedWidget {
  const _HoverScope({required this.host, required super.child});
  final WatchHoverHostState host;
  @override
  bool updateShouldNotify(_HoverScope old) => old.host != host;
}

/// Places the hover card centred on its poster, so it grows over it and the
/// posters beside it, kept 16 from every edge.
class WatchCardSpot extends SingleChildLayoutDelegate {
  const WatchCardSpot(this.poster);
  final Rect poster;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.max(0, math.min(watchHoverWidth, constraints.maxWidth - 32)), maxHeight: math.max(0, constraints.maxHeight - 32));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (poster.center.dx - childSize.width / 2).clamp(16, math.max(16, size.width - 16 - childSize.width)),
    (poster.center.dy - childSize.height / 2).clamp(16, math.max(16, size.height - 16 - childSize.height)),
  );

  @override
  bool shouldRelayout(WatchCardSpot old) => old.poster != poster;
}

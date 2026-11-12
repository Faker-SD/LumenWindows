import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/device.dart';
import 'look.dart';

export '../core/device.dart';

// Everything for the remote lives here. A TV is drawn on one fixed canvas (see
// tvCanvasHeight in look.dart), and focus, Back and long presses are settled in
// one place, so a screen only has to say what is special about it.

/// Asks the focused thing for its menu: long press OK, or the remote's menu key.
class TvMenuIntent extends Intent {
  const TvMenuIntent();
}

bool isOk(LogicalKeyboardKey k) => k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.gameButtonA;
bool isBack(LogicalKeyboardKey k) => k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.browserBack || k == LogicalKeyboardKey.gameButtonB;

const longPress = Duration(milliseconds: 500);

/// The shell and the frame talk through this. There is one of each.
class TvNav {
  VoidCallback? toBar;
  VoidCallback? toContent;

  /// Back with nothing left to close: content to the bar, then Home, then asks
  /// before leaving.
  VoidCallback? back;

  /// The remote's search key: straight to listening.
  VoidCallback? listen;

  /// The bar tab to land on when a part with its own frame, such as Movies & Shows,
  /// hands back to Vesper. Read once by the shell.
  String? returnTab;

  /// A note's keys, reached by a long press because a note never takes focus.
  final notes = FocusScopeNode(debugLabel: 'tv notes');
  final _backs = <bool Function()>[];
}

final tvNav = TvNav();

// For measuring a box: build with --dart-define=vesper.frames=true and read logcat.
const _meter = bool.fromEnvironment('vesper.frames');

void _logFrames(List<FrameTiming> frames) {
  for (final f in frames) {
    debugPrint('frame ${f.buildDuration.inMilliseconds} ${f.rasterDuration.inMilliseconds} ${f.totalSpan.inMilliseconds}');
  }
}

class _StartNode extends FocusNode {
  _StartNode() : super(canRequestFocus: false, skipTraversal: true, debugLabel: 'tv start');
}

/// Marks where a screen wants focus to begin, in place of its top left corner.
/// It adds nothing to the layout, so it can wrap slivers too.
class TvStart extends StatefulWidget {
  const TvStart({super.key, required this.child});
  final Widget child;
  @override
  State<TvStart> createState() => _TvStartState();
}

class _TvStartState extends State<TvStart> {
  final _node = _StartNode();
  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => isTv ? Focus(focusNode: _node, includeSemantics: false, child: widget.child) : widget.child;
}

FocusNode? _topLeft(Iterable<FocusNode> nodes) {
  FocusNode? best;
  for (final n in nodes) {
    if (n is FocusScopeNode || n.context == null) continue;
    final a = n.rect;
    final b = best?.rect;
    if (b == null || a.top < b.top - 4 || ((a.top - b.top).abs() <= 4 && a.left < b.left)) best = n;
  }
  return best;
}

/// Where focus should land inside [scope]: a marked start, or else the top left.
FocusNode? tvStartIn(FocusNode scope) {
  for (final mark in scope.descendants.whereType<_StartNode>()) {
    final hit = _topLeft(mark.traversalDescendants);
    if (hit != null) return hit;
  }
  return _topLeft(scope.traversalDescendants);
}

/// The lowest row inside [area], for coming back up into it from below.
FocusNode? tvBottomIn(FocusNode area) {
  FocusNode? best;
  for (final n in area.traversalDescendants) {
    if (n is FocusScopeNode) continue;
    final a = n.rect;
    final b = best?.rect;
    if (b == null || a.bottom > b.bottom + 4 || ((a.bottom - b.bottom).abs() <= 4 && a.left < b.left)) best = n;
  }
  return best;
}

/// Opens a page. On a TV it goes on top of the one it came from, so Back
/// returns to the same tile. The desktop has its side panel and goes across.
void goOrPush(BuildContext context, String path) => isTv ? context.push<void>(path) : context.go(path);

/// Keeps a page's pinned header from covering what is focused beneath it.
class TvInset extends InheritedWidget {
  const TvInset({super.key, required this.top, required super.child});
  final double top;
  @override
  bool updateShouldNotify(TvInset old) => old.top != top;
}

const _scrollTime = Duration(milliseconds: 170);
const _padAcross = 72.0;
const _padDown = 56.0;

// Near the start of a list it goes all the way, so the page's title comes back.
const _snapHome = 130.0;

/// Scrolls every list around [context] so it sits clear of the edges, with room
/// left for its lift and rim.
void revealFocus(BuildContext context) {
  RenderObject? box = context.findRenderObject();
  var at = context;
  var list = Scrollable.maybeOf(at);
  final inset = context.getInheritedWidgetOfExactType<TvInset>()?.top ?? 0;
  while (list != null && box != null) {
    final view = RenderAbstractViewport.maybeOf(box);
    if (view != null && box.attached && list.position.hasContentDimensions) {
      final p = list.position;
      final down = list.axisDirection == AxisDirection.down || list.axisDirection == AxisDirection.up;
      final lead = view.getOffsetToReveal(box, 0).offset - (down ? _padDown + inset : _padAcross);
      final trail = view.getOffsetToReveal(box, 1).offset + (down ? _padDown : _padAcross);
      var to = p.pixels;
      // Too tall to show with room on both sides: its top edge decides, every
      // time. Otherwise one move scrolled up for the room above and the next
      // back down for the room below, so a row of posters bobbed up and down as
      // Left and Right went along it (the owner's Google TV, 2026-11-11).
      if (trail - lead > p.viewportDimension + 0.5) {
        to = lead;
      } else if (lead < to) {
        to = lead;
      } else if (trail > to) {
        to = trail;
      }
      // Only on the way back up. Going down it would undo the scroll that shows this.
      if (to < _snapHome && to < p.pixels) to = 0;
      to = to.clamp(p.minScrollExtent, p.maxScrollExtent);
      if ((to - p.pixels).abs() > 0.5) {
        final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (still) {
          p.jumpTo(to);
        } else {
          p.animateTo(to, duration: _scrollTime, curve: ease);
        }
      }
    }
    at = list.context;
    box = at.findRenderObject();
    list = Scrollable.maybeOf(at);
  }
}

/// How traversal moves focus on a TV. It never lands against an edge.
void tvReveal(FocusNode node, {ScrollPositionAlignmentPolicy? alignmentPolicy, double? alignment, Duration? duration, Curve? curve}) {
  node.requestFocus();
  final c = node.context;
  if (c != null) revealFocus(c);
}

/// Scrolls the nearest list that can still move in [d], for text and long gaps
/// that hold nothing to focus. True if something moved.
bool tvScrollOn(BuildContext context, TraversalDirection d) {
  final down = d == TraversalDirection.up || d == TraversalDirection.down;
  final ahead = d == TraversalDirection.down || d == TraversalDirection.right;
  var list = Scrollable.maybeOf(context);
  while (list != null) {
    final vertical = list.axisDirection == AxisDirection.down || list.axisDirection == AxisDirection.up;
    final p = list.position;
    if (vertical == down && (ahead ? p.extentAfter : p.extentBefore) > 1) {
      final to = (p.pixels + (ahead ? 1 : -1) * p.viewportDimension * 0.7).clamp(p.minScrollExtent, p.maxScrollExtent);
      p.animateTo(to, duration: _scrollTime, curve: ease);
      return true;
    }
    list = Scrollable.maybeOf(list.context);
  }
  return false;
}

ScrollableState? _columnOf(FocusNode n) {
  final c = n.context;
  if (c == null || !c.mounted) return null;
  var list = Scrollable.maybeOf(c);
  while (list != null && list.axisDirection != AxisDirection.down && list.axisDirection != AxisDirection.up) {
    list = Scrollable.maybeOf(list.context);
  }
  return list;
}

/// Flutter's own Up and Down look only inside the scrolling area they start in,
/// as long as that area has anything further that way, so a box in another
/// area, such as a form pane between a page's choices and its button, is jumped
/// over. This is the nearest thing straight above or below in just that case.
/// Null leaves the move to Flutter.
FocusNode? _nestedNeighbour(FocusNode node, TraversalDirection d) {
  final scope = node.nearestScope;
  final c = node.context;
  if (scope == null || c == null || !c.mounted) return null;
  final r = node.rect;
  final down = d == TraversalDirection.down;
  final mine = Scrollable.maybeOf(c, axis: Axis.vertical);
  if (mine == null) return null;
  FocusNode? best;
  double? gap;
  var narrowed = false;
  for (final n in scope.traversalDescendants) {
    if (n == node || n is FocusScopeNode || n.context == null) continue;
    final o = n.rect;
    if (!(down ? o.center.dy >= r.bottom : o.center.dy <= r.top)) continue;
    if (Scrollable.maybeOf(n.context!, axis: Axis.vertical) == mine) narrowed = true;
    if (o.left >= r.right || o.right <= r.left) continue;
    final g = down ? o.top - r.bottom : r.top - o.bottom;
    // A tie goes to the one nearer the middle, as Flutter's own does.
    final nearer = gap == null || g < gap - 1 || ((g - gap).abs() <= 1 && (o.center.dx - r.center.dx).abs() < (best!.rect.center.dx - r.center.dx).abs());
    if (nearer) {
      gap = g;
      best = n;
    }
  }
  if (best == null || !narrowed) return null;
  return Scrollable.maybeOf(best.context!, axis: Axis.vertical) == mine ? null : best;
}

// Whether the part of [n] inside the up-and-down list it sits in reaches the
// line from [top] to [bottom], rather than only a part scrolled out of the
// list. Sideways lists don't count: the next card along may be just off the
// edge, and Right should still reach it.
bool _inView(FocusNode n, double top, double bottom) {
  final c = n.context;
  if (c == null || !c.mounted) return false;
  final list = _columnOf(n);
  final box = list?.context.findRenderObject();
  if (list == null || box is! RenderBox || !box.attached) return true;
  final from = box.localToGlobal(Offset.zero).dy;
  final shownTop = n.rect.top < from ? from : n.rect.top;
  final shownBottom = n.rect.bottom > from + box.size.height ? from + box.size.height : n.rect.bottom;
  return shownTop < bottom && shownBottom > top;
}

/// Moves focus one step. Left and Right stay on the same line: the framework
/// would otherwise jump to whatever is nearest on another row. Up and Down stay
/// in a list until it ends, and past that only go straight on, so the last row
/// of a list stays put instead of jumping to the next pane. False at an edge.
bool tvMove(FocusNode node, TraversalDirection d) {
  if (node is FocusScopeNode && node.traversalDescendants.isEmpty) return false;
  // In settings rows, the very next row comes first, before anything else here.
  if (node is! FocusScopeNode && (d == TraversalDirection.up || d == TraversalDirection.down) && node.context?.findAncestorWidgetOfExactType<TvRows>() != null) {
    final next = _nextRow(node, d);
    if (next != null) {
      final scope = node.nearestScope;
      final policy = node.context == null ? null : FocusTraversalGroup.maybeOf(node.context!);
      if (scope != null && policy is DirectionalFocusTraversalPolicyMixin) policy.invalidateScopeData(scope);
      tvReveal(next);
      return true;
    }
  }
  if ((d == TraversalDirection.up || d == TraversalDirection.down) && node is! FocusScopeNode) {
    final column = _columnOf(node);
    final scope = node.nearestScope;
    if (column != null && scope != null) {
      final r = node.rect;
      final down = d == TraversalDirection.down;
      bool past(FocusNode n) => n != node && n is! FocusScopeNode && (down ? n.rect.center.dy >= r.bottom : n.rect.center.dy <= r.top);
      bool under(FocusNode n) => n.rect.left < r.right && n.rect.right > r.left;
      if (!scope.traversalDescendants.any((n) => past(n) && (under(n) || _columnOf(n) == column))) return false;
    }
  }
  if (d == TraversalDirection.left || d == TraversalDirection.right) {
    final scope = node.nearestScope;
    final r = node.rect;
    final ahead = d == TraversalDirection.right;
    bool inLine(FocusNode n) {
      if (n == node || n is FocusScopeNode) return false;
      final o = n.rect;
      return (ahead ? o.center.dx >= r.right : o.center.dx <= r.left) && o.top < r.bottom && o.bottom > r.top;
    }

    if (node is! FocusScopeNode && scope != null && !scope.traversalDescendants.any(inLine)) return false;
    // A tile scrolled up or down out of its list still has a place on the
    // line, under a fixed header, and Flutter would pick it. When one is in
    // line, the nearest one in view is taken instead, as a person sees it.
    if (node is! FocusScopeNode && scope != null) {
      final line = scope.traversalDescendants.where(inLine).toList();
      final mine = _columnOf(node);
      bool hidden(FocusNode n) => _columnOf(n) != mine && !_inView(n, r.top, r.bottom);
      if (line.any(hidden)) {
        final shown = line.where((n) => !hidden(n)).toList();
        if (shown.isEmpty) return false;
        double gap(FocusNode n) => ahead ? n.rect.left - r.right : r.left - n.rect.right;
        shown.sort((a, b) => switch (gap(a).compareTo(gap(b))) { 0 => (a.rect.center.dy - r.center.dy).abs().compareTo((b.rect.center.dy - r.center.dy).abs()), final c => c });
        final policy = node.context == null ? null : FocusTraversalGroup.maybeOf(node.context!);
        if (policy is DirectionalFocusTraversalPolicyMixin) policy.invalidateScopeData(scope);
        FocusTraversalPolicy.defaultTraversalRequestFocusCallback(shown.first);
        return true;
      }
    }
  }
  if (node is! FocusScopeNode && (d == TraversalDirection.up || d == TraversalDirection.down)) {
    final nested = _nestedNeighbour(node, d);
    if (nested != null) {
      // Flutter remembers its own moves so it can retrace them, and this one
      // bypasses it, so that memory would send the next move back here.
      final scope = node.nearestScope;
      final policy = node.context == null ? null : FocusTraversalGroup.maybeOf(node.context!);
      if (scope != null && policy is DirectionalFocusTraversalPolicyMixin) policy.invalidateScopeData(scope);
      nested.requestFocus();
      return true;
    }
  }
  return node.focusInDirection(d);
}

/// Marks a page of settings rows, where Up and Down go row by row ([_nextRow])
/// rather than Flutter's way. Everywhere else keeps Flutter's way.
class TvRows extends StatelessWidget {
  const TvRows({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// Up and Down go to the very next row, and on it to the nearest thing across.
/// Flutter's own move favours what lies straight below, however far down, so
/// in Settings a row whose switch sits further right was jumped over: Side
/// menu in Appearance, and Down needed a trip to the right first (the owner's
/// Google TV, 2026-11-11). Null leaves the move to Flutter.
FocusNode? _nextRow(FocusNode node, TraversalDirection d) {
  final scope = node.nearestScope;
  final c = node.context;
  if (scope == null || c == null || !c.mounted) return null;
  final r = node.rect;
  final down = d == TraversalDirection.down;
  final found = <FocusNode>[];
  for (final n in scope.traversalDescendants) {
    if (n == node || n is FocusScopeNode || n.context == null) continue;
    final o = n.rect;
    if (o.isEmpty || !(down ? o.top >= r.bottom - 2 : o.bottom <= r.top + 2)) continue;
    // A row further down the page counts, and the page scrolls to it; a tile
    // scrolled off the end of a sideways list does not.
    if (!_inViewAcross(n)) continue;
    found.add(n);
  }
  if (found.isEmpty) return null;
  double gap(FocusNode n) => down ? n.rect.top - r.bottom : r.top - n.rect.bottom;
  final nearest = found.map(gap).reduce((a, b) => a < b ? a : b);
  // The next row: everything starting within a few units of the nearest.
  final row = found.where((n) => gap(n) <= nearest + 8).toList();
  double across(FocusNode n) {
    final o = n.rect;
    if (o.left < r.right && o.right > r.left) return 0;
    return o.left >= r.right ? o.left - r.right : r.left - o.right;
  }

  row.sort((a, b) => switch (across(a).compareTo(across(b))) { 0 => (a.rect.center.dx - r.center.dx).abs().compareTo((b.rect.center.dx - r.center.dx).abs()), final x => x });
  return row.first;
}

// Whether a tile in a sideways list shows within that list, not scrolled off
// its left or right end.
bool _inViewAcross(FocusNode n) {
  final c = n.context;
  if (c == null || !c.mounted) return false;
  final list = Scrollable.maybeOf(c, axis: Axis.horizontal);
  final box = list?.context.findRenderObject();
  if (list == null || box is! RenderBox || !box.attached) return true;
  final from = box.localToGlobal(Offset.zero).dx;
  return n.rect.right > from + 1 && n.rect.left < from + box.size.width - 1;
}

/// Puts the fixed canvas on any screen, and owns what the remote does before a
/// screen has a say: Back, long press, and keeping focus somewhere visible.
class TvFrame extends StatefulWidget {
  const TvFrame({super.key, required this.child, required this.navigator});
  final Widget child;
  final GlobalKey<NavigatorState> navigator;
  @override
  State<TvFrame> createState() => _TvFrameState();
}

class _TvFrameState extends State<TvFrame> with WidgetsBindingObserver {
  final _policy = ReadingOrderTraversalPolicy(requestFocusCallback: tvReveal);
  Timer? _hold;
  bool _okDown = false;
  bool _held = false;
  bool _queued = false;

  @override
  void initState() {
    super.initState();
    // Android starts in touch mode, which would hide every focus state until a key is pressed.
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    FocusManager.instance.addListener(_changed);
    if (_meter) WidgetsBinding.instance.addTimingsCallback(_logFrames);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _hold?.cancel();
    FocusManager.instance.removeListener(_changed);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Focus left on a bare scope means a dialog just opened or something focused
  // just went. Nothing would show, so the next frame gives it a real home.
  void _changed() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _settle();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _settle() {
    final p = FocusManager.instance.primaryFocus;
    if (p == null || p == FocusManager.instance.rootScope) return tvNav.toContent?.call();
    if (p is! FocusScopeNode) return;
    // The note that held focus has gone.
    if (p == tvNav.notes && p.traversalDescendants.isEmpty) return p.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    final hit = tvStartIn(p);
    if (hit != null) {
      tvReveal(hit);
    } else if (p.context != null && tvNav.toBar != null && Navigator.maybeOf(p.context!) != null && widget.navigator.currentState?.canPop() != true) {
      // A page with nothing to press leaves the bar as the only place to be.
      tvNav.toBar!();
    }
  }

  void _menu() {
    final c = FocusManager.instance.primaryFocus?.context;
    if (c != null) Actions.maybeInvoke<TvMenuIntent>(c, const TvMenuIntent());
  }

  bool get _hasNote => tvNav.notes.traversalDescendants.isNotEmpty;

  void _toNote() {
    final hit = tvStartIn(tvNav.notes);
    if (hit != null) hit.requestFocus();
  }

  void _longPress() {
    _held = true;
    if (_hasNote && !tvNav.notes.hasFocus) return _toNote();
    _menu();
  }

  KeyEventResult _ok(KeyEvent e) {
    // Holding OK repeats the key, and that must never press a thing twice.
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    final c = FocusManager.instance.primaryFocus?.context;
    if (e is KeyDownEvent) {
      final menu = c != null && Actions.maybeFind<TvMenuIntent>(c) != null;
      if (!menu && !_hasNote) return KeyEventResult.ignored;
      _okDown = true;
      _held = false;
      _hold = Timer(longPress, _longPress);
      return KeyEventResult.handled;
    }
    if (!_okDown) return KeyEventResult.ignored;
    _hold?.cancel();
    _okDown = false;
    if (!_held && c != null) Actions.maybeInvoke<ActivateIntent>(c, const ActivateIntent());
    return KeyEventResult.handled;
  }

  void _back() {
    if (tvNav.notes.hasFocus) return tvNav.notes.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    final root = widget.navigator.currentState;
    if (root != null && root.canPop()) {
      root.maybePop();
      return;
    }
    for (final b in tvNav._backs.reversed) {
      if (b()) return;
    }
    tvNav.back?.call();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    if (_meter && e is KeyDownEvent) debugPrint('key ${k.keyLabel}');
    if (isBack(k)) {
      if (e is KeyDownEvent) _back();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu) {
      if (e is KeyDownEvent) _menu();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.browserSearch) {
      if (e is KeyDownEvent) tvNav.listen?.call();
      return KeyEventResult.handled;
    }
    return isOk(k) ? _ok(e) : KeyEventResult.ignored;
  }

  // Android 16 can send Back here instead of as a key.
  @override
  Future<bool> didPopRoute() async {
    if (!mounted) return false;
    _back();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final k = mq.size.height / tvCanvasHeight;
    final canvas = Size(mq.size.width / k, tvCanvasHeight);
    return MediaQuery(
      // The keyboard floats over the app, so nothing here resizes for it.
      data: mq.copyWith(size: canvas, devicePixelRatio: mq.devicePixelRatio * k, padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero, viewInsets: EdgeInsets.zero, systemGestureInsets: EdgeInsets.zero, textScaler: TextScaler.noScaling),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: Actions(
          actions: {
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
              final at = FocusManager.instance.primaryFocus;
              if (at != null) tvMove(at, i.direction);
              return null;
            }),
          },
          child: FocusTraversalGroup(
            policy: _policy,
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(size: canvas, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Handles Back for something a screen keeps open itself, like a drill-down.
/// While [active] it comes before the shell, and the latest one comes first.
class TvBackScope extends StatefulWidget {
  const TvBackScope({super.key, required this.child, required this.onBack, this.active = true});
  final Widget child;
  final VoidCallback onBack;
  final bool active;
  @override
  State<TvBackScope> createState() => _TvBackScopeState();
}

class _TvBackScopeState extends State<TvBackScope> {
  bool _run() {
    if (!widget.active) return false;
    widget.onBack();
    return true;
  }

  @override
  void initState() {
    super.initState();
    tvNav._backs.add(_run);
  }

  @override
  void dispose() {
    tvNav._backs.remove(_run);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One column of a two-column screen. It keeps its own place, and what lies past
/// its edge is the screen's to decide, rather than whatever happens to line up.
class TvPane extends StatelessWidget {
  const TvPane({super.key, required this.node, required this.child, this.onLeft, this.onRight});
  final FocusScopeNode node;
  final Widget child;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;

  void _move(DirectionalFocusIntent i) {
    final at = FocusManager.instance.primaryFocus;
    if (at == null || tvMove(at, i.direction)) return;
    final c = at.context;
    if (c != null && tvScrollOn(c, i.direction)) return;
    if (i.direction == TraversalDirection.up) tvNav.toBar?.call();
    if (i.direction == TraversalDirection.left) onLeft?.call();
    if (i.direction == TraversalDirection.right) onRight?.call();
  }

  @override
  Widget build(BuildContext context) => !isTv
      ? child
      : Actions(
          actions: {
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
              _move(i);
              return null;
            }),
          },
          child: FocusScope(node: node, child: child),
        );
}

/// Adds a menu to whatever is focused inside [child], on a TV only.
class TvMenu extends StatelessWidget {
  const TvMenu({super.key, required this.child, required this.onMenu});
  final Widget child;
  final VoidCallback onMenu;
  @override
  Widget build(BuildContext context) => !isTv
      ? child
      : Actions(
          actions: {
            TvMenuIntent: CallbackAction<TvMenuIntent>(onInvoke: (_) {
              onMenu();
              return null;
            }),
          },
          child: child,
        );
}

/// Opens a popup under the widget at [context]. Works out the place inside the
/// root overlay, because the TV canvas is scaled and global positions are not.
/// It opens on the root navigator too, or the page's own would offset it.
Future<T?> showMenuBelow<T>(BuildContext context, List<PopupMenuEntry<T>> items) {
  final box = context.findRenderObject()! as RenderBox;
  final over = Overlay.of(context, rootOverlay: true).context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(box.size.bottomLeft(Offset.zero), ancestor: over);
  return showMenu<T>(context: context, useRootNavigator: true, position: RelativeRect.fromLTRB(at.dx, at.dy, over.size.width - at.dx, over.size.height - at.dy), items: items);
}

/// A text box on a remote. Moving past it must not open the keyboard, so the
/// real field stays out of focus until OK. Up, Down and Back leave it again.
class TvField extends StatefulWidget {
  const TvField({super.key, required this.child, this.open = false, this.radius = 11});
  final Widget child;

  /// Opens the keyboard straight away, for a dialog that is only this field.
  final bool open;
  final double radius;
  @override
  State<TvField> createState() => _TvFieldState();
}

class _TvFieldState extends State<TvField> {
  final _outer = FocusNode(debugLabel: 'tv field');
  FocusNode? _inner;
  bool _editing = false;
  bool _hot = false;

  @override
  void initState() {
    super.initState();
    if (isTv && widget.open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _outer.requestFocus();
        _edit();
      });
    }
  }

  @override
  void dispose() {
    _inner?.removeListener(_innerChanged);
    _outer.dispose();
    super.dispose();
  }

  void _edit() {
    if (_editing) return;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final inner = _outer.descendants.where((n) => n.canRequestFocus && !n.skipTraversal).firstOrNull;
      // A disabled field has nothing to open.
      if (inner == null) return setState(() => _editing = false);
      _inner = inner..addListener(_innerChanged);
      inner.requestFocus();
    });
  }

  void _innerChanged() {
    if (_editing && !(_inner?.hasFocus ?? false)) _stop();
  }

  void _stop() {
    _inner?.removeListener(_innerChanged);
    _inner = null;
    if (!mounted) return;
    setState(() => _editing = false);
    _outer.requestFocus();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (!_editing) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final leave = k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp;
    if (!isBack(k) && !leave) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _stop();
      if (leave) _outer.focusInDirection(k == LogicalKeyboardKey.arrowDown ? TraversalDirection.down : TraversalDirection.up);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          _edit();
          return null;
        }),
      },
      child: Focus(
        focusNode: _outer,
        onKeyEvent: _key,
        onFocusChange: (v) => setState(() => _hot = v),
        child: GestureDetector(
          onTap: _edit,
          child: AbsorbPointer(
            absorbing: !_editing,
            child: ExcludeFocus(
              excluding: !_editing,
              child: AnimatedContainer(
                duration: quick,
                curve: ease,
                foregroundDecoration: ShapeDecoration(shape: squircle(widget.radius, side: BorderSide(color: _hot && !_editing ? Ink0.text : Colors.transparent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside))),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes a raw gesture reachable by remote, with the same rim as everything
/// else. Off a TV it is just [child], which keeps its own gestures.
class Press0 extends StatefulWidget {
  const Press0({super.key, required this.child, required this.onTap, this.radius = 12, this.onLeft, this.onRight});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  /// For a control that adjusts: Left and Right move it instead of focus.
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  @override
  State<Press0> createState() => _Press0State();
}

class _Press0State extends State<Press0> {
  bool _hot = false;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final run = k == LogicalKeyboardKey.arrowLeft ? widget.onLeft : (k == LogicalKeyboardKey.arrowRight ? widget.onRight : null);
    if (run == null) return KeyEventResult.ignored;
    run();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    return Focus(
      onKeyEvent: _key,
      canRequestFocus: false,
      skipTraversal: true,
      child: FocusableActionDetector(
        enabled: widget.onTap != null || widget.onLeft != null,
        onShowFocusHighlight: (v) => setState(() => _hot = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
        child: AnimatedContainer(
          duration: quick,
          curve: ease,
          foregroundDecoration: ShapeDecoration(shape: squircle(widget.radius, side: BorderSide(color: _hot ? Ink0.text : Colors.transparent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside))),
          child: widget.child,
        ),
      ),
    );
  }
}

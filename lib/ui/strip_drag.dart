import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// How far a held mouse must move before a row follows it. Flutter's own mouse
/// drag starts after one pixel, so a click that wobbles a little would scroll
/// the row instead of opening what is under it.
const mouseDragSlop = 6.0;

/// The pointers a row scrolls itself for when dragged. A mouse is left to
/// [MouseDrag], which waits for [mouseDragSlop].
const touchDragDevices = {PointerDeviceKind.touch, PointerDeviceKind.trackpad, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus, PointerDeviceKind.unknown};

/// Lets a mouse drag a sideways row the way a finger does, gliding on when let
/// go fast. Once the row moves, the press can no longer open the card under
/// it, so a drag never opens anything; a plain click still does. Pressing a
/// row that is still gliding stops it. Touch and trackpads keep the row's own
/// dragging, and the wheel is untouched.
class MouseDrag extends StatefulWidget {
  const MouseDrag({super.key, required ScrollController this.controller, required this.child}) : row = null, onStart = null, onEnd = null;

  /// For something laid over a row, such as a hover card: a drag that starts
  /// on it moves the row under it. [row] finds that row's position when the
  /// drag starts; [onStart] and [onEnd] say when it begins and is over.
  const MouseDrag.over({super.key, required ScrollPosition? Function() this.row, required this.child, this.onStart, this.onEnd}) : controller = null;

  /// The row's own controller, holding exactly one scroll position.
  final ScrollController? controller;
  final ScrollPosition? Function()? row;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  final Widget child;
  @override
  State<MouseDrag> createState() => _MouseDragState();
}

class _MouseDragState extends State<MouseDrag> {
  Drag? _drag;
  ScrollHoldController? _hold;

  ScrollPosition? get _position {
    final c = widget.controller;
    if (c == null) return widget.row?.call();
    return c.positions.length == 1 ? c.position : null;
  }

  void _down(DragDownDetails _) {
    // Over a row, a press must not stop what it shows: only a drag moves it.
    if (widget.controller != null) _hold = _position?.hold(() => _hold = null);
  }

  void _start(DragStartDetails d) {
    widget.onStart?.call();
    _drag = _position?.drag(d, () => _drag = null);
  }

  void _update(DragUpdateDetails d) => _drag?.update(d);

  void _end(DragEndDetails d) {
    _drag?.end(d);
    _drag = null;
    widget.onEnd?.call();
  }

  void _cancel() => _drop(tell: true);

  void _drop({required bool tell}) {
    _hold?.cancel();
    final dragging = _drag != null;
    _drag?.cancel();
    _hold = _drag = null;
    if (dragging && tell) widget.onEnd?.call();
  }

  @override
  void dispose() {
    _drop(tell: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracker = ScrollConfiguration.of(context).velocityTrackerBuilder(context);
    return RawGestureDetector(
      gestures: {
        _MouseDragRecognizer: GestureRecognizerFactoryWithHandlers<_MouseDragRecognizer>(
          () => _MouseDragRecognizer(debugOwner: this),
          (r) => r
            ..dragStartBehavior = DragStartBehavior.down
            ..onDown = _down
            ..onStart = _start
            ..onUpdate = _update
            ..onEnd = _end
            ..onCancel = _cancel
            ..velocityTrackerBuilder = tracker,
        ),
      },
      child: widget.child,
    );
  }
}

class _MouseDragRecognizer extends HorizontalDragGestureRecognizer {
  _MouseDragRecognizer({super.debugOwner}) : super(supportedDevices: const {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) => globalDistanceMoved.abs() > mouseDragSlop;
}

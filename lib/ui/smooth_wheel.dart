import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';

/// A page the mouse wheel glides instead of moving in jumps (the owner, 2026-12-26: Movies felt less fluid than
/// the page beside it). Each turn of the wheel adds to where the page is heading, so a quick spin runs on. A
/// touchpad's small steps already glide, and stay as they are; so does everything with motion turned down.
class SmoothWheel extends ScrollController {
  SmoothWheel({super.debugLabel});

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _Gliding(physics: physics, context: context, initialPixels: initialScrollOffset, keepScrollOffset: keepScrollOffset, oldPosition: oldPosition, debugLabel: debugLabel);
}

/// A wheel's notch is 100 on Windows; anything under this is a touchpad.
const _notch = 50.0;
const _glide = Duration(milliseconds: 260);

class _Gliding extends ScrollPositionWithSingleContext {
  _Gliding({required super.physics, required super.context, super.initialPixels, super.keepScrollOffset, super.oldPosition, super.debugLabel});

  // Where the wheel is taking the page, while it glides.
  double? _goal;
  int _turn = 0;

  @override
  void pointerScroll(double delta) {
    final at = context.notificationContext;
    if (delta.abs() < _notch || (at != null && MediaQuery.disableAnimationsOf(at))) {
      _goal = null;
      return super.pointerScroll(delta);
    }
    // turned back the other way: from where it is, not from where it was going
    final from = _goal != null && (_goal! - pixels).sign == delta.sign ? _goal! : pixels;
    final to = math.min(math.max(from + delta, minScrollExtent), maxScrollExtent);
    if (to == pixels) return;
    _goal = to;
    final mine = ++_turn;
    updateUserScrollDirection(delta < 0 ? ScrollDirection.forward : ScrollDirection.reverse);
    animateTo(to, duration: _glide, curve: Curves.easeOutCubic).whenComplete(() {
      if (mine == _turn) _goal = null;
    });
  }
}

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/data/look_data.dart';

/// Draws the whole app larger or smaller. Everything below lays out on a canvas
/// of `size / k` and is painted back up to fill the window, so type, rows, gaps
/// and dialogs all grow together without one screen changing. Pointer events
/// come back through the same transform.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.scale, required this.child});
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final k = fitScale(scale, mq.size.width, mq.size.height);
    return MediaQuery(
      data: mq.copyWith(size: mq.size / k, devicePixelRatio: mq.devicePixelRatio * k, padding: mq.padding / k, viewPadding: mq.viewPadding / k, viewInsets: mq.viewInsets / k),
      child: _ScaledBox(k, child: child),
    );
  }
}

class _ScaledBox extends SingleChildRenderObjectWidget {
  const _ScaledBox(this.k, {required Widget super.child});
  final double k;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScaled(k);
  @override
  void updateRenderObject(BuildContext context, _RenderScaled box) => box.k = k;
}

class _RenderScaled extends RenderProxyBox {
  _RenderScaled(this._k);
  double _k;
  set k(double v) {
    if (v == _k) return;
    _k = v;
    markNeedsLayout();
  }

  Matrix4 get _matrix => Matrix4.diagonal3Values(_k, _k, 1);

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(size / _k));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    if (_k == 1) return context.paintChild(c, offset);
    layer = context.pushTransform(needsCompositing, offset, _matrix, (ctx, at) => ctx.paintChild(c, at), oldLayer: layer is TransformLayer ? layer as TransformLayer : null);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintTransform(transform: _matrix, position: position, hitTest: (r, p) => child?.hitTest(r, position: p) ?? false);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.multiply(_matrix);
}

/// Sits over the whole window to catch Ctrl and the mouse wheel. It lets every
/// press and hover through. It is first in the hit test, so it claims the wheel
/// ahead of any list underneath, which would otherwise scroll as well.
class ZoomWheel extends StatelessWidget {
  const ZoomWheel({super.key, required this.onStep});
  final ValueChanged<int> onStep;

  void _signal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !HardwareKeyboard.instance.isControlPressed || e.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) => onStep(e.scrollDelta.dy < 0 ? 1 : -1));
  }

  @override
  Widget build(BuildContext context) => Listener(behavior: HitTestBehavior.translucent, onPointerSignal: _signal);
}

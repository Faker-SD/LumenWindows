import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';

/// A thin volume bar, 0 to 100, drawn here rather than with Material's Slider,
/// which showed as a plain grey box over the pop-out's picture on Windows (the
/// owner's screenshot, 2026-11-11). A click or a drag sets the level; the
/// mouse wheel nudges it.
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.value, required this.onChanged, this.width = 80, this.height = 30, this.label = 'Volume'});
  final double value;
  final ValueChanged<double> onChanged;
  final double width;
  final double height;
  final String label;

  static const _thumb = 6.0;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 100.0);
    final span = width - _thumb * 2;
    double at(double x) => (((x - _thumb) / span) * 100).clamp(0.0, 100.0);
    return Semantics(
      slider: true,
      label: label,
      value: '${v.round()}',
      increasedValue: '${(v + 5).clamp(0, 100).round()}',
      decreasedValue: '${(v - 5).clamp(0, 100).round()}',
      onIncrease: () => onChanged((v + 5).clamp(0, 100)),
      onDecrease: () => onChanged((v - 5).clamp(0, 100)),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) onChanged((v - e.scrollDelta.dy.sign * 5).clamp(0, 100));
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onChanged(at(d.localPosition.dx)),
            onHorizontalDragStart: (d) => onChanged(at(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) => onChanged(at(d.localPosition.dx)),
            child: SizedBox(
              width: width,
              height: height,
              child: CustomPaint(painter: _LevelPaint(v / 100)),
            ),
          ),
        ),
      ),
    );
  }
}

class _LevelPaint extends CustomPainter {
  _LevelPaint(this.f);
  final double f;

  @override
  void paint(Canvas canvas, Size size) {
    const r = LevelBar._thumb;
    final y = size.height / 2;
    final left = r, right = size.width - r;
    final x = left + (right - left) * f;
    final track = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(left, y), Offset(right, y), track..color = Colors.white.withValues(alpha: 0.28));
    if (x > left) canvas.drawLine(Offset(left, y), Offset(x, y), track..color = Colors.white);
    canvas.drawCircle(Offset(x, y + 0.5), r + 1, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(Offset(x, y), r, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LevelPaint old) => old.f != f;
}

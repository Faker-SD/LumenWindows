import 'package:flutter/material.dart';

import '../ui/look.dart';

// The pop-out window's own look, shared by the live stream and Movies & Shows.

/// The title over the pop-out's picture, readable on any frame.
final popOutTitle = ts(13.5, w: FontWeight.w500, c: Colors.white).copyWith(shadows: const [Shadow(color: Colors.black87, blurRadius: 6)]);

/// A round glass key on the pop-out. It has no tooltip: the pop-out floats above
/// the navigator, where there is no overlay to show one in.
class PopOutKey extends StatelessWidget {
  const PopOutKey(this.icon, this.label, this.onTap, {super.key, this.size = 30});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Glass0(
            radius: size / 2,
            blur: 12,
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: size * 0.53, color: Ink0.text),
            ),
          ),
        ),
      ),
    );
  }
}

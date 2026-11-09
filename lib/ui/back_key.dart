import 'package:flutter/material.dart';

import 'look.dart';

/// The way back at the top of a page: a large target that lights up under the
/// mouse, its arrow leaning the way it goes, and a ring for a keyboard or remote.
class BackKey extends StatefulWidget {
  const BackKey({super.key, required this.onTap, this.label = 'Back'});
  final VoidCallback onTap;
  final String label;
  @override
  State<BackKey> createState() => _BackKeyState();
}

class _BackKeyState extends State<BackKey> {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.accent;
    final lit = _hover || _focus;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 110),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(10, 9, 18, 9),
            decoration: BoxDecoration(
              color: lit ? c.withValues(alpha: 0.16) : c.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _focus ? c : c.withValues(alpha: lit ? 0.35 : 0), width: _focus ? 2 : 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSlide(
                  offset: Offset(lit ? -0.18 : 0, 0),
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(Icons.chevron_left_rounded, size: 24, color: c),
                ),
                const SizedBox(width: 4),
                Text(widget.label, style: ts(16, w: FontWeight.w500, c: c)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

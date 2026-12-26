import 'package:flutter/material.dart';

import '../ui/look.dart';
import 'send_report.dart' show didntWork;

/// The controls over a film: one line of keys and what is on, with the timeline
/// under it. It is glass so the picture stays in view behind it.
class PlayerDock extends StatelessWidget {
  const PlayerDock({super.key, required this.transport, required this.info, required this.tools, required this.scrub});
  final List<Widget> transport;
  final Widget info;
  final List<Widget> tools;
  final Widget scrub;

  static const _tint = Color(0x661A1B22);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    child: Glass0(
      radius: 24,
      blur: 26,
      tint: _tint,
      liquid: true,
      child: Padding(
        // Tall enough to read and hit at a glance, over any picture.
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ...transport,
                const SizedBox(width: 14),
                Expanded(child: info),
                const SizedBox(width: 14),
                DockKey(Icons.flag_outlined, 'Didn\'t work', () => didntWork(context)),
                ...tools,
              ],
            ),
            Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 0), child: scrub),
          ],
        ),
      ),
    ),
  );
}

class DockKey extends StatelessWidget {
  const DockKey(this.icon, this.tip, this.onTap, {super.key, this.main = false});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;

  /// Play and pause, which everything else stands behind.
  final bool main;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Card0(
        onTap: onTap,
        instant: true,
        radius: 14,
        // Lumen's: Play in its orange, the rest lit by it under the mouse (the owner, 2026-12-02)
        color: main ? context.accent : Colors.transparent,
        hoverColor: main ? Color.lerp(context.accent, Colors.white, 0.15) : context.accent.withValues(alpha: 0.22),
        pad: EdgeInsets.all(main ? 11 : 9),
        child: Icon(icon, size: main ? 28 : 24, color: main ? onAccent(context.accent) : Ink0.text),
      ),
    ),
  );
}

/// What is playing, at a glance.
class DockInfo extends StatelessWidget {
  const DockInfo({super.key, this.logo, required this.title, this.line, this.tag});
  final Widget? logo;
  final String title;
  final String? line;
  final Widget? tag;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (logo != null) ...[logo!, const SizedBox(width: 12)],
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16.5, w: FontWeight.w600)),
            if (line != null) ...[const SizedBox(height: 2), Text(line!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim))],
          ],
        ),
      ),
      if (tag != null) ...[const SizedBox(width: 10), tag!],
    ],
  );
}

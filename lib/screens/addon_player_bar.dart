import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../core/sources/skip_segments.dart' show SkipPart;
import '../ui/look.dart';

// The movies player's bar, split up as Nuvio's (the owner's ask, 2026-11-10):
// marks where the intro, recap and credits begin and end, and above it the
// part playing now and the time.

const _partNames = {'intro': 'Opening', 'recap': 'Recap', 'credits': 'Ending'};

/// The part playing now on the left, in gold, and [time] on the right.
class PartLine extends StatelessWidget {
  const PartLine({super.key, required this.parts, required this.pos, required this.time});
  final ValueListenable<List<SkipPart>> parts;
  final Duration pos;
  final String time;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: parts,
    builder: (_, all, _) {
      final at = pos.inMilliseconds / 1000;
      final inside = all.where((p) => at >= p.start && at < p.end).firstOrNull;
      return Row(
        children: [
          if (inside != null) Text(_partNames[inside.kind] ?? inside.kind, style: ts(14, w: FontWeight.w600, c: const Color(0xFFD4AF37))),
          const Spacer(),
          Text(time, style: ts(15, w: FontWeight.w600)),
        ],
      );
    },
  );
}

/// Small dark cuts across the bar at each part's start and end; [total] in ms.
class PartMarks extends StatelessWidget {
  const PartMarks({super.key, required this.parts, required this.total});
  final ValueListenable<List<SkipPart>> parts;
  final double total;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: parts,
      builder: (_, all, _) => LayoutBuilder(
        builder: (_, box) => Stack(
          children: [
            for (final p in all)
              for (final t in [p.start, p.end])
                if (t > 0 && t * 1000 < total) Positioned(left: box.maxWidth * t * 1000 / total - 1.5, top: box.maxHeight / 2 - 5, child: Container(width: 3, height: 10, color: Colors.black)),
          ],
        ),
      ),
    ),
  );
}

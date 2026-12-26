import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/data/subtitle_data.dart';
import 'look.dart';
import 'subtitle_look.dart';

/// A line drawn as the player draws it, over a picture bright at one side and dark at the other, following every
/// change to the subtitles' settings. The picture is part of a larger one, so the letters are big enough to judge.
class SubtitleSample extends StatelessWidget {
  const SubtitleSample({super.key, this.height = 200, this.scale = 0.55});
  final double height;

  /// The letters against their size on a 1080p picture.
  final double scale;

  @override
  Widget build(BuildContext context) {
    final look = subtitleLookOf(context.store.subtitleStyle);
    // as far up this picture as the player puts them up its own
    final up = look.padding.bottom / 1080 * height * 1.6;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: height,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFFE9C38F), Color(0xFF7C8FA6), Color(0xFF1B2634)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        padding: EdgeInsets.fromLTRB(12, 0, 12, math.max(6, up)),
        alignment: Alignment.bottomCenter,
        child: Text(subtitleSample, textAlign: TextAlign.center, style: look.style, textScaler: TextScaler.linear(scale)),
      ),
    );
  }
}

/// [child], a page that scrolls by itself, with the sample beside it at the right, or over it in a narrow window.
class SubtitleBeside extends StatelessWidget {
  const SubtitleBeside({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final wide = box.maxWidth >= 860;
      final sample = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) Padding(padding: const EdgeInsets.only(left: 2, bottom: 8), child: Text('Your subtitles', style: ts(13, c: Ink0.dim))),
          SubtitleSample(height: wide ? 210 : 96, scale: wide ? 0.55 : 0.45),
        ],
      );
      // the page keeps its place in the tree whichever way they stand, so a resize never sends it back to its top
      return Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        verticalDirection: VerticalDirection.up,
        crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.stretch,
        children: [
          Expanded(child: child),
          SizedBox(width: wide ? 24 : 0, height: wide ? 0 : 8),
          if (wide) SizedBox(width: (box.maxWidth * 0.34).clamp(300.0, 400.0), child: Padding(padding: const EdgeInsets.only(top: 34), child: sample)) else sample,
        ],
      );
    },
  );
}

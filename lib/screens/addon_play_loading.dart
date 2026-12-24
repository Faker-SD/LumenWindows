import 'package:flutter/material.dart';

import '../core/sources/stremio.dart';
import '../ui/art.dart';
import '../ui/look.dart';

/// Another episode opening in Lumen's own player: its loading screen at once, the show's picture, its name, the
/// episode and Loading, as the TV and the phone show it (the owner, 2026-12-24: Previous and Next kept the old
/// episode on screen with a small spinner).
Widget episodeLoading(AddonItem item, AddonVideo v) => ColoredBox(
  color: Colors.black,
  child: Stack(fit: StackFit.expand, children: [
    Opacity(opacity: 0.45, child: Art(item.background ?? item.poster, cache: 1280, fallback: const SizedBox.shrink())),
    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Color(0xE6000000)]))),
    Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(item.name, textAlign: TextAlign.center, style: ts(30, w: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('S${v.season} E${v.episode}${v.title.isEmpty ? '' : ' · ${v.title}'}', textAlign: TextAlign.center, style: ts(16, c: Ink0.dim)),
        const SizedBox(height: 22),
        const SizedBox(width: 180, child: LinearProgressIndicator(minHeight: 3, color: Colors.white, backgroundColor: Color(0x33FFFFFF))),
        const SizedBox(height: 10),
        Text('Loading', style: ts(14, c: Ink0.dim)),
      ]),
    ),
  ]),
);

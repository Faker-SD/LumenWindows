import 'package:flutter/material.dart';

import '../../core/data/look_data.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

/// Movies' keys at the top right: IPTV Movies on or off, as the TV has it (the owner, 2026-12-23: on the page
/// itself, not only in Settings), and Customize.
class WatchTopKeys extends StatelessWidget {
  const WatchTopKeys({super.key, required this.onCustomize});
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // on: Movies plays from the IPTV (add-ons off), Lumen's catalog still showing
    final iptv = s.moviesAddonsOff;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      WPill(iptv ? 'IPTV Movies: on' : 'IPTV Movies: off', icon: Icons.live_tv_rounded, on: iptv, onTap: () => s.setPref(moviesAddonsOffPref, iptv ? '0' : '1')),
      const SizedBox(width: 6),
      WPill('Customize', icon: Icons.tune_rounded, onTap: onCustomize),
    ]);
  }
}

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/addon_data.dart';
import '../../core/data/profile_data.dart';
import '../../core/device.dart' show isTv;
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

/// The notice about the starting collections, sent away.
const watchStartNotePref = 'watch.start_note_off';

/// Someone new with no TMDB key: one card for Discover, Platform Streaming, Genres and Decades, how to have them, and
/// a way to send it off (the owner, 2026-12-26; three notes at once were too many, 2026-12-21).
class WatchStartNote extends StatelessWidget {
  const WatchStartNote({super.key, required this.side});
  final double side;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (isTv || s.kidsMode || s.watchPref(watchStartNotePref) == '1') return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 18, 14, 20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF3C2388), Color(0xFF1B2A5C)]),
          borderRadius: BorderRadius.circular(W0.cardR),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Discover, Netflix, genres and decades', style: wt(20, w: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                    'Four rows of ready collections. They need a free TMDB key of your own: make an account at themoviedb.org, open Settings, API, and copy the key into Settings, Integrations here.',
                    style: wt(15, c: const Color(0xFFD5D5E0), height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  WPill('Add my free key', icon: Icons.key_rounded, onTap: () => context.go('/watch/settings')),
                ],
              ),
            ),
            WRound(Icons.close_rounded, tip: "Don't show this again", size: 40, onTap: () => s.setWatchPref(watchStartNotePref, '1')),
          ],
        ),
      ),
    );
  }
}

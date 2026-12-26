import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../ui/tv.dart';
import '../../ui/watch_look.dart';

/// Nothing to show yet: no addons, or only addons that give streams without
/// lists of titles. Says which, and what to do.
class WatchHomeEmpty extends StatelessWidget {
  const WatchHomeEmpty({this.streamsOnly = const []});
  final List<String> streamsOnly;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, W0.top, 24, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.theaters_rounded, size: 48, color: W0.text3),
            const SizedBox(height: 16),
            if (streamsOnly.isEmpty)
              Text(
                'Add an addon to fill Movies & Shows. Paste its link on the Addons page.',
                textAlign: TextAlign.center,
                style: wt(18, c: W0.text2, height: 1.45),
              )
            else ...[
              Text(
                '${_names(streamsOnly)} ${streamsOnly.length == 1 ? 'gives' : 'give'} streams, but no lists of titles.',
                textAlign: TextAlign.center,
                style: wt(20, w: FontWeight.w700, height: 1.35),
              ),
              const SizedBox(height: 10),
              Text(
                'Home is built from lists of movies and series. Add an addon that has them, and your streams play from its titles.',
                textAlign: TextAlign.center,
                style: wt(16, c: W0.text2, height: 1.5),
              ),
            ],
            const SizedBox(height: 24),
            TvStart(
              child: WPlayPill('Add an addon', icon: Icons.add_rounded, onTap: () => context.go('/watch/addons')),
            ),
          ],
        ),
      ),
    ),
  );
}

String _names(List<String> n) => n.length <= 2 ? n.join(' and ') : '${n.take(n.length - 1).join(', ')} and ${n.last}';

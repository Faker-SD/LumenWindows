import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/addon_events.dart' show warmAddonEvents;
import '../core/sources/espn_scores.dart' show espnResting;
import '../ui/look.dart';

// The key gives up waiting by then, while the refresh carries on behind it.
const _longest = Duration(seconds: 20);

/// A small key on the Sports page that asks the score feed again now, for
/// today, instead of waiting for the next regular refresh. It stops spinning
/// after 20 seconds at most, and says so when ESPN is not answering.
class RefreshScoresKey extends StatefulWidget {
  const RefreshScoresKey({super.key});
  @override
  State<RefreshScoresKey> createState() => _RefreshScoresKeyState();
}

class _RefreshScoresKeyState extends State<RefreshScoresKey> {
  bool _busy = false;

  // the addons' live events read ahead as Sports opens, so a game's page has them at once (the owner, 2026-12-21)
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) warmAddonEvents(context.storeOnce);
    });
    // and again while it stays open, so a game pressed starts at once (the owner, 2026-12-27)
    _ahead = Timer.periodic(const Duration(minutes: 4), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) warmAddonEvents(context.storeOnce);
    });
  }

  Timer? _ahead;
  @override
  void dispose() {
    _ahead?.cancel();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    final s = context.storeOnce;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await s.refreshScores().timeout(_longest);
    } on TimeoutException {
      // Still going; the scores come in as each league answers.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (espnResting) messenger?.showSnackBar(const SnackBar(content: Text('ESPN is not answering right now. Lumen tries again in a minute.'), width: 460));
  }

  // It stays pressable while it spins, since a key that turns itself off drops
  // a remote's focus. A press then does nothing.
  // A round key, the same as the header's other quiet keys beside it.
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Refresh scores now',
    child: Card0(
      onTap: _go,
      instant: true,
      radius: 19,
      pad: const EdgeInsets.all(9),
      color: Colors.transparent,
      edge: Ink0.line,
      child: _busy
          ? const SizedBox.square(
              dimension: 18,
              child: Padding(
                padding: EdgeInsets.all(1),
                child: CircularProgressIndicator(strokeWidth: 2, color: Ink0.dim),
              ),
            )
          : const Icon(Icons.refresh_rounded, size: 18, color: Ink0.text),
    ),
  );
}

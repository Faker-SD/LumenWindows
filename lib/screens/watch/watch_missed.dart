import 'package:flutter/material.dart';

import '../../core/data/addon_missed.dart';
import '../../core/sources/failure.dart';
import '../../core/sync/lumen_sync.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import '../source_page.dart' show askFirst;

/// The Lumen account's addons that would not install here: which site each is
/// on, why, and a way to ask again or take it off. Nothing when all are in.
class MissedAddons extends StatefulWidget {
  const MissedAddons({super.key});
  @override
  State<MissedAddons> createState() => _MissedAddonsState();
}

class _MissedAddonsState extends State<MissedAddons> {
  final _busy = <String>{};

  Future<void> _again(MissedAddon m) async {
    if (!_busy.add(m.link)) return;
    setState(() {});
    final why = await context.storeOnce.retryMissed(m);
    if (!mounted) return;
    setState(() => _busy.remove(m.link));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(why == null ? 'Installed.' : 'Not installed. ${addonFailure(why)}'), width: 460, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _off(MissedAddon m) async {
    final ok = await askFirst(
      context,
      'Take ${m.site} off your account?',
      'It leaves Lumen on your TV, phone and computer. To have it back, paste its link again.',
      'Take it off',
    );
    if (!ok || !mounted) return;
    context.storeOnce.dropMissed(m);
    LumenSync.running?.syncNow();
  }

  @override
  Widget build(BuildContext context) {
    final list = context.store.missedAddons;
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('On your account, not working · ${list.length}', style: wt(18, w: FontWeight.w700)),
        const SizedBox(height: 14),
        for (final m in list)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: W0.card, borderRadius: BorderRadius.circular(W0.cardR)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.site, style: wt(18, w: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(addonFailure(m.problem), style: wt(14, c: W0.text2, height: 1.35)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    WPill(_busy.contains(m.link) ? 'Asking' : 'Try again', icon: Icons.refresh_rounded, onTap: () => _again(m)),
                    WPill('Take off my account', icon: Icons.delete_outline_rounded, onTap: () => _off(m)),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
      ],
    );
  }
}

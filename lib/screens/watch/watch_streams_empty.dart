import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../ui/watch_look.dart';

/// Opens the addons page over this one, so Back comes straight here to look again.
void openAddons(BuildContext context) => context.push('/watch/addons');

/// No addon has anything for this yet: look again, or add an addon that might.
class StreamsEmpty extends StatelessWidget {
  const StreamsEmpty({super.key, required this.onRefresh});
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('None of your addons has a stream for this yet.', style: wt(17, c: W0.text2, height: 1.45)),
        const SizedBox(height: 6),
        Text('Another addon may have one.', style: wt(15, c: W0.text3, height: 1.45)),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            WPill('Refresh', icon: Icons.refresh_rounded, onTap: onRefresh),
            WPill('Add an addon', icon: Icons.add_rounded, onTap: () => openAddons(context)),
          ],
        ),
      ],
    ),
  );
}

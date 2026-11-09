import 'package:flutter/material.dart';

import '../core/data/for_you_data.dart';
import '../ui/look.dart';
import 'for_you_setup.dart';
import 'settings_look.dart' show SettingHead;
import 'source_page.dart' show SettingLine, askFirst;

/// Settings, For You: where the person lives, nearby cities, and what they
/// took out. A Kids profile has no For You.
class ForYouSection extends StatelessWidget {
  const ForYouSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (!s.hasForYou) return Text('Kids profiles have no For You.', style: ts(14.5, c: Ink0.dim));
    final place = s.forYouPlace;
    final dropped = s.forYouDropped();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Group0(
          children: [
            SettingLine('Where you live', note: 'Your own stations come first in For You. This stays on this device.', trailing: Action0(place?.label ?? 'Not set', onTap: () => showForYouSetup(context))),
            SettingLine('Sports and teams', note: 'The same teams Sports follows. Their regional channels join For You.', trailing: Action0('Change', onTap: () => showForYouSetup(context, step: 1))),
            SettingLine('Show nearby cities', note: 'Stations from cities around yours, each under its city\'s name.', trailing: Switch(value: s.forYouNearby, onChanged: (v) => s.forYouNearby = v)),
            SettingLine(
              'Start over',
              note: 'Clears what you added, removed and moved in For You. Where you live, sports and teams stay.',
              trailing: Action0('Start over', onTap: () async {
                if (await askFirst(context, 'Start For You over?', 'What you added, removed and moved goes back to how Vesper made it.', 'Start over')) s.startForYouOver();
              }),
            ),
          ],
        ),
        if (dropped.isNotEmpty) ...[
          const SettingHead('Removed from For You'),
          Group0(
            children: [
              for (final d in dropped)
                SettingLine('${d['label'] ?? d['station']}', trailing: TextButton(onPressed: () => s.restoreToForYou(d['station'] as String), child: Text('Put back', style: ts(14, w: FontWeight.w500, c: context.accent)))),
            ],
          ),
        ],
      ],
    );
  }
}

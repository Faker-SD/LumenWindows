import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/play_data.dart';
import '../core/data/profile_data.dart';
import '../ui/look.dart';
import 'channel_dialogs.dart';
import 'channel_menu.dart';
import 'source_page.dart' show SettingLine, askFirst;

String _hiddenWords(int channels, int groups) {
  if (channels == 0 && groups == 0) return 'Nothing hidden';
  String count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';
  return [if (channels > 0) count(channels, 'channel'), if (groups > 0) count(groups, 'group')].join(', ');
}

/// Settings for which channels show up and the order they come in. A Kids
/// profile has none of it, because all of this reaches what the owner set.
class ChannelsSection extends StatelessWidget {
  const ChannelsSection({super.key});

  Future<void> _showAll(BuildContext context) async {
    final s = context.storeOnce;
    if (await askFirst(context, 'Show everything again?', 'Every hidden channel and group comes back into your lists, the Guide and channel up and down.', 'Show everything')) s.showEverything();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (s.kidsMode) return Text('Ask the owner of this Vesper to change these.', style: ts(15, c: Ink0.dim));
    final channels = s.hiddenChannelCount();
    final groups = s.hiddenGroups().length;
    final hidden = channels + groups > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose what shows up, and the order it comes in.', style: ts(15, c: Ink0.dim)),
        const SizedBox(height: 14),
        Group0(
          children: [
            SettingLine(
              'Hidden channels',
              note: 'While hidden, it is gone from Live, the Guide and channel up and down. Review brings any of it back.',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_hiddenWords(channels, groups), style: ts(13.5, c: Ink0.dim)),
                  const SizedBox(width: 12),
                  Action0('Review', onTap: () => showHidden(context)),
                ],
              ),
            ),
            SettingLine(
              'Clean up channels',
              note: 'Clear out whole countries, languages or kinds of channel at once. Nothing is deleted.',
              below: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Action0('Clean up', onTap: () => showCleanup(context)),
                  Action0('Show everything again', onTap: hidden ? () => _showAll(context) : null),
                ],
              ),
            ),
            SettingLine('Group order', note: 'Choose which groups come first. Live and the Guide use the same order.', trailing: Action0('Change order', onTap: () => showGroupOrder(context))),
          ],
        ),
      ],
    );
  }
}

/// How a channel fills the screen until you choose something else for it. It
/// belongs on the Playback page, which the lead wires in.
class DefaultPictureLine extends StatelessWidget {
  const DefaultPictureLine({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final on = s.defaultPicture;
    return SettingLine(
      'Default picture',
      note: 'Used for any channel you have not set a picture for in the player.',
      below: Wrap(spacing: 6, runSpacing: 6, children: [for (final p in pictureChoices) Tag(p, on: p == on, onTap: () => s.setDefaultPicture(p))]),
    );
  }
}

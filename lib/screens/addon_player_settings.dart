import 'package:flutter/material.dart';

import '../core/data/addon_data.dart';
import '../ui/look.dart';
import '../ui/watch_look.dart';
import 'settings_playback.dart' show PlaybackSection;
import 'watch/watch_player_settings.dart' show PlayerClock, playerClockPlacePref, playerClockPref;
import 'watch/watch_settings.dart' show WatchSettingsTab, watchSettingsPart;

/// The clock over the film in Lumen's own player, as set in its settings.
typedef AddonPlayerClock = PlayerClock;

/// The player's settings, a panel at the right over the film, as on the TV and the phone (the owner, 2026-12-23):
/// the clock, then every Movies playback setting (starting, the stream picked, skipping, subtitles and their look),
/// then the player's picture, sound and subtitles.
class AddonPlayerSettings extends StatefulWidget {
  const AddonPlayerSettings({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  State<AddonPlayerSettings> createState() => _AddonPlayerSettingsState();
}

class _AddonPlayerSettingsState extends State<AddonPlayerSettings> {
  int _tab = 0;

  Widget _line(String name, List<String> choices, String key) {
    final s = context.store;
    final at = (int.tryParse(s.watchPref(key) ?? '') ?? 0).clamp(0, choices.length - 1);
    return WFocus(
      onTap: () => setState(() => s.setWatchPref(key, '${(at + 1) % choices.length}')),
      radius: 12,
      builder: (_, lit) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: lit ? accentNow : Colors.transparent, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(child: Text(name, style: wt(15, w: FontWeight.w600))),
          Text(choices[at], style: wt(14, c: lit ? Colors.white : W0.text2)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    GestureDetector(onTap: widget.onClose, child: const ColoredBox(color: Color(0x55000000))),
    Align(
      alignment: Alignment.centerRight,
      child: Material(
        color: const Color(0xF7101216),
        child: SizedBox(
          width: (MediaQuery.sizeOf(context).width * 0.4).clamp(460.0, 640.0),
          height: double.infinity,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Player settings', style: wt(22, w: FontWeight.w700))),
                IconButton(onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, color: Colors.white)),
              ]),
              const SizedBox(height: 6),
              Text('CLOCK', style: wt(11.5, w: FontWeight.w600, c: W0.text3)),
              _line('Clock while watching', const ['Off', 'Time', 'Time left', 'Finish time', 'All three'], playerClockPref),
              _line('Clock position', const ['Top right', 'Top left', 'Bottom right'], playerClockPlacePref),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final (i, name) in const ['Movies playback', 'Picture, sound and subtitles'].indexed) WPill(name, on: _tab == i, onTap: () => setState(() => _tab = i)),
              ]),
              const SizedBox(height: 10),
              Expanded(child: _tab == 0 ? watchSettingsPart(WatchSettingsTab.media) : ListView(children: const [PlaybackSection()])),
            ]),
          ),
        ),
      ),
    ),
  ]);
}

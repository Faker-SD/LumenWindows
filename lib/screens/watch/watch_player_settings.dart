import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/data/addon_data.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import 'watch_player_panels.dart' show WatchPanel;
import 'watch_settings.dart' show WatchSettingsTab, watchSettingsPart;

// The player's own settings, at the right as on the TV (the owner, 2026-12-23): the clock over the film first, then
// every Movies playback setting (starting, the stream picked, skipping intros, subtitles and their look).

/// The clock over the film: 0 off, 1 the time, 2 time left, 3 when it ends, 4 all three.
const playerClockPref = 'player.clock';
const playerClockPlacePref = 'player.clock_place';
const _modes = ['Off', 'Time', 'Time left', 'Finish time', 'All three'];
const _places = ['Top right', 'Top left', 'Bottom right'];

int _int(Store s, String k) => int.tryParse(s.watchPref(k) ?? '') ?? 0;

class PlayerSettingsPanel extends StatelessWidget {
  const PlayerSettingsPanel({super.key, required this.onClose});
  final VoidCallback onClose;

  Widget _line(BuildContext c, String name, List<String> choices, String key) {
    final s = c.store;
    final at = _int(s, key).clamp(0, choices.length - 1);
    return WFocus(
      onTap: () => s.setWatchPref(key, '${(at + 1) % choices.length}'),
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
  Widget build(BuildContext context) => WatchPanel(
    title: 'Player settings',
    onClose: onClose,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('CLOCK', style: wt(11.5, w: FontWeight.w600, c: W0.text3)),
      const SizedBox(height: 6),
      _line(context, 'Clock while watching', _modes, playerClockPref),
      _line(context, 'Clock position', _places, playerClockPlacePref),
      const SizedBox(height: 14),
      Expanded(child: watchSettingsPart(WatchSettingsTab.media)),
    ]),
  );
}

/// The clock over the film, as set in the player's settings.
class PlayerClock extends StatefulWidget {
  const PlayerClock({super.key, required this.left});
  final Duration Function() left;
  @override
  State<PlayerClock> createState() => _PlayerClockState();
}

class _PlayerClockState extends State<PlayerClock> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 10), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final mode = _int(s, playerClockPref);
    if (mode == 0) return const SizedBox.shrink();
    String hm(DateTime d) => TimeOfDay.fromDateTime(d).format(context);
    final now = DateTime.now(), left = widget.left();
    final leftS = left > Duration.zero ? (left.inMinutes >= 60 ? '${left.inHours}h ${left.inMinutes % 60}m left' : '${left.inMinutes.clamp(1, 59)}m left') : '';
    final ends = left > Duration.zero ? 'Ends ${hm(now.add(left))}' : '';
    final text = switch (mode) {
      2 => leftS.isEmpty ? hm(now) : leftS,
      3 => ends.isEmpty ? hm(now) : ends,
      4 => [hm(now), if (leftS.isNotEmpty) leftS, if (ends.isNotEmpty) ends].join('  ·  '),
      _ => hm(now),
    };
    final place = _int(s, playerClockPlacePref);
    return Align(
      alignment: place == 1 ? Alignment.topLeft : place == 2 ? Alignment.bottomRight : Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(12)),
            child: Text(text, style: wt(15, w: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}

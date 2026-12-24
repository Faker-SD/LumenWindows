import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;

import '../../core/data/play_data.dart' show StreamStats;
import '../../core/data/player_prefs.dart';
import '../../core/store.dart';
import '../../ui/watch_look.dart';
import 'watch_player_deck.dart';
import 'watch_player_panels.dart' show WatchPanel;
import 'watch_settings.dart' show WatchSettingsTab, watchSettingsPart;

// The player's More panel: speed, picture shape, subtitle delay, sound
// delay, night mode and stream stats. Picture in picture is not here: it is
// the Pop out key beside Full screen, and P (watch_player_popout.dart).

/// How the picture meets the screen. Done in Flutter, as the main player does,
/// because the video is drawn to a texture the size of the frame.
enum WShape {
  fit('Fit', BoxFit.contain),
  fill('Fill', BoxFit.fill),
  crop('Crop', BoxFit.cover);

  const WShape(this.label, this.box);
  final String label;
  final BoxFit box;
}

const watchSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
const _subStep = Duration(milliseconds: 100);
const _subMost = Duration(seconds: 10);

/// "0.5×", "1×", "1.25×".
String speedName(double v) => '${v == v.roundToDouble() ? v.toInt() : v}×';

/// "0 s", "+0.2 s", "-0.05 s".
String delayName(Duration d) {
  if (d == Duration.zero) return '0 s';
  final s = (d.inMilliseconds.abs() / 1000).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${d.isNegative ? '-' : '+'}$s s';
}

/// The More panel's settings for one player. Speed, shape, delays and night
/// mode last for this player.
class WatchTune extends ChangeNotifier {
  WatchTune(this._s, this._d) {
    audioDelay = Duration(milliseconds: _s.playerPrefs.audioDelayMs);
  }
  final Store _s;
  final WatchDeck _d;
  double speed = 1;
  WShape shape = WShape.fit;
  Duration subDelay = Duration.zero;
  late Duration audioDelay;
  bool night = false;
  bool stats = false;

  void setSpeed(double v) {
    speed = v;
    unawaited(_d.setSpeed(v));
    notifyListeners();
  }

  void setShape(WShape s) {
    shape = s;
    notifyListeners();
  }

  void nextShape() => setShape(WShape.values[(shape.index + 1) % WShape.values.length]);

  void moveSubtitles(int steps) {
    final ms = (subDelay + _subStep * steps).inMilliseconds.clamp(-_subMost.inMilliseconds, _subMost.inMilliseconds);
    subDelay = Duration(milliseconds: ms);
    unawaited(_d.setSubtitleDelay(subDelay));
    notifyListeners();
  }

  void moveSound(int steps) {
    final ms = (audioDelay.inMilliseconds + audioDelayStepMs * steps).clamp(-audioDelayMostMs, audioDelayMostMs);
    audioDelay = Duration(milliseconds: ms);
    unawaited(_d.setAudioDelay(audioDelay));
    notifyListeners();
  }

  void toggleNight() {
    night = !night;
    unawaited(_d.setNight(night));
    notifyListeners();
  }

  void toggleStats() {
    stats = !stats;
    notifyListeners();
  }

  /// The subtitle look. Its size is set once, in Subtitles, Style.
  SubtitleViewConfiguration look(SubtitleViewConfiguration base) => base;
}

class MorePanel extends StatelessWidget {
  const MorePanel({super.key, required this.tune, required this.onClose, this.onDownload, this.onSettings});
  final WatchTune tune;
  final VoidCallback onClose;

  /// The player's settings, in a panel of their own at the right.
  final VoidCallback? onSettings;

  /// Downloads what is playing, from this stream. Null when it can't.
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) => WatchPanel(
    title: 'More',
    onClose: onClose,
    child: ListenableBuilder(
      listenable: tune,
      builder: (_, _) => ListView(
        padding: const EdgeInsets.only(right: 8, bottom: 24),
        children: [
          // the player's own settings, opened over the film (the owner, 2026-12-23: as the other app keeps them in
          // its player): starting, the stream picked, skipping intros, subtitles and their look
          _head('Player settings'),
          Align(alignment: Alignment.centerLeft, child: WPill('All player settings', icon: Icons.settings_rounded, onTap: onSettings ?? () => _settings(context))),
          _head('Speed'),
          _chips([for (final v in watchSpeeds) (speedName(v), tune.speed == v, () => tune.setSpeed(v))]),
          _head('Picture'),
          _chips([for (final s in WShape.values) (s.label, tune.shape == s, () => tune.setShape(s))]),
          _head('Subtitle delay'),
          _stepper(tune.subDelay, earlier: 'Subtitles earlier', later: 'Subtitles later', onMove: tune.moveSubtitles),
          _head('Sound delay'),
          _stepper(tune.audioDelay, earlier: 'Sound earlier', later: 'Sound later', onMove: tune.moveSound),
          _head('Sound and details'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              WPill('Night mode', icon: Icons.nightlight_round, on: tune.night, onTap: tune.toggleNight),
              WPill('Show stream stats', icon: Icons.insights_rounded, on: tune.stats, onTap: tune.toggleStats),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Night mode evens out loud and quiet scenes on Dolby sound. Other sound plays as it is.', style: wt(13, c: W0.text3, height: 1.4)),
          ),
          if (onDownload case final download?) ...[
            _head('Download'),
            Align(alignment: Alignment.centerLeft, child: WPill('Download this', icon: Icons.download_rounded, onTap: download)),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Saves this stream to your PC, to watch later with no internet. It shows in Downloads.', style: wt(13, c: W0.text3, height: 1.4)),
            ),
          ],
        ],
      ),
    ),
  );

  static void _settings(BuildContext context) => unawaited(showDialog<void>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (c) => Dialog(
      backgroundColor: const Color(0xF2141416),
      insetPadding: const EdgeInsets.symmetric(horizontal: 80, vertical: 40),
      child: SizedBox(width: 820, child: Padding(padding: const EdgeInsets.fromLTRB(24, 18, 12, 0), child: watchSettingsPart(WatchSettingsTab.media))),
    ),
  ));

  static Widget _head(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      text,
      style: wt(14, w: FontWeight.w600, c: W0.text2),
    ),
  );

  static Widget _chips(List<(String, bool, VoidCallback)> items) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final (label, on, tap) in items) WPill(label, on: on, onTap: tap)],
  );

  static Widget _stepper(Duration value, {required String earlier, required String later, required ValueChanged<int> onMove}) => Row(
    children: [
      WRound(Icons.remove_rounded, tip: earlier, size: 44, onTap: () => onMove(-1)),
      SizedBox(
        width: 110,
        child: Text(
          delayName(value),
          textAlign: TextAlign.center,
          style: wt(16, w: FontWeight.w600),
        ),
      ),
      WRound(Icons.add_rounded, tip: later, size: 44, onTap: () => onMove(1)),
    ],
  );
}

/// Live numbers for the stream, over the picture. Reads them each second.
class WatchStatsBox extends StatefulWidget {
  const WatchStatsBox({super.key, required this.deck});
  final WatchDeck deck;
  @override
  State<WatchStatsBox> createState() => _WatchStatsBoxState();
}

class _WatchStatsBoxState extends State<WatchStatsBox> {
  Timer? _t;
  StreamStats _now = const StreamStats();

  Future<void> _read() async {
    final s = await widget.deck.stats();
    if (mounted) setState(() => _now = s);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _read());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: 320,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xDB111111),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x29FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Stream stats', style: wt(14, w: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final (name, value) in _now.rows())
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(name, style: wt(13, c: W0.text2)),
                  ),
                  Expanded(
                    child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(13)),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

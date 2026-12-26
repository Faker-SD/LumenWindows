import 'package:flutter/material.dart';

import '../core/data/addon_data.dart';
import '../core/data/play_data.dart' show pictureZooms;
import '../core/data/player_prefs.dart';
import '../core/data/subtitle_data.dart';
import '../core/addons/streams.dart' show StreamPrefs;
import '../core/data/play_extras_data.dart' show PlayExtras;
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/subtitle_beside.dart';
import '../ui/tv.dart' show isTv;
import '../ui/watch_look.dart';
import 'player_panels.dart' show pictures;
import 'settings_playback.dart' show languageChoices;
import 'watch/watch_player_settings.dart' show PlayerClock, playerClockPlacePref, playerClockPref;
import 'watch/watch_settings.dart' show watchAutoplayChoices, watchAutoplayPref;

/// The clock over the film in Lumen's own player, as set in its settings.
typedef AddonPlayerClock = PlayerClock;

/// The player's settings, a panel at the right over the film, as on the TV and the phone: every option already
/// laid out, one line each, a click (or Enter) for the next choice and the arrow at its left for the one before
/// (the owner, 2026-12-24: the earlier panel opened Settings' own folded pages inside it).
class AddonPlayerSettings extends StatefulWidget {
  const AddonPlayerSettings({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  State<AddonPlayerSettings> createState() => _AddonPlayerSettingsState();
}

class _AddonPlayerSettingsState extends State<AddonPlayerSettings> {
  Widget _head(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 16, 0, 4),
    child: Text(name.toUpperCase(), style: wt(11.5, w: FontWeight.w600, c: W0.text3)),
  );

  // One option: its name, its choice, a click for the next one and ‹ for the one before.
  Widget _line<T>(String name, List<T> values, T now, String Function(T) label, void Function(T) set) {
    final at = values.contains(now) ? values.indexOf(now) : 0;
    void go(int by) => setState(() => set(values[(at + by + values.length) % values.length]));
    return WFocus(
      onTap: () => go(1),
      radius: 12,
      builder: (_, lit) => Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        decoration: BoxDecoration(color: lit ? accentNow : Colors.transparent, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(child: Text(name, style: wt(15, w: FontWeight.w600))),
          InkWell(
            onTap: () => go(-1),
            borderRadius: BorderRadius.circular(20),
            child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.chevron_left_rounded, size: 20, color: lit ? Colors.white : W0.text3)),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 110),
            child: Text(label(values[at]), textAlign: TextAlign.center, style: wt(14, w: FontWeight.w600, c: lit ? Colors.white : W0.text2)),
          ),
          Icon(Icons.chevron_right_rounded, size: 20, color: lit ? Colors.white : W0.text3),
        ]),
      ),
    );
  }

  Widget _onOff(Store s, String name, String pref, {bool on = true}) =>
      _line<bool>(name, const [false, true], on ? s.pref(pref) != '0' : s.pref(pref) == '1', (v) => v ? 'On' : 'Off', (v) => s.setPref(pref, v ? '1' : '0'));

  Widget _watchLine(Store s, String name, List<String> choices, String key) => _line<int>(
    name,
    [for (var i = 0; i < choices.length; i++) i],
    (int.tryParse(s.watchPref(key) ?? '') ?? 0).clamp(0, choices.length - 1),
    (i) => choices[i],
    (i) => s.setWatchPref(key, '$i'),
  );

  List<Widget> _lines(Store s) {
    final p = s.playerPrefs;
    final langs = languageChoices(stream: true);
    final auto = watchAutoplayChoices.containsKey(s.watchPref(watchAutoplayPref)) ? s.watchPref(watchAutoplayPref)! : 'first';
    final max = StreamPrefs.read(s.watchPref).maxQuality;
    final delays = [for (var d = -audioDelayMostMs; d <= audioDelayMostMs; d += audioDelayStepMs) d];
    return [
      _head('Episodes'),
      _onOff(s, 'Auto-play next episode', autoNextPref),
      _line<int>('Are you still watching?', const [0, 1, 2, 3], s.stillWatchingAfter.clamp(0, 3), (n) => n == 0 ? 'Off' : 'After $n', (v) => s.stillWatchingAfter = v),
      _onOff(s, 'Next episode button', nextButtonPref),
      _head('Starting'),
      _line<String>('Autoplay', watchAutoplayChoices.keys.toList(), auto, (k) => watchAutoplayChoices[k]!, (v) => s.setWatchPref(watchAutoplayPref, v)),
      _line<int>('Best quality up to', const [2160, 1080, 720], max, (q) => q == 2160 ? '4K' : '${q}p', (v) => s.setWatchPref(StreamPrefs.maxKey, '$v')),
      _head('Controls and clock'),
      _line<double>('Hide the controls after', hideSteps, hideSteps.contains(p.hideAfterS) ? p.hideAfterS! : (isTv ? hideDefaultTvS : hideDefaultS),
          (v) => v == 0 ? 'Never' : '${v == v.roundToDouble() ? v.round() : v} s', (v) => s.setPref(hideAfterPref, '$v')),
      _onOff(s, 'Show stream details', detailsPref, on: false),
      _watchLine(s, 'Clock while watching', const ['Off', 'Time', 'Time left', 'Finish time', 'All three'], playerClockPref),
      _watchLine(s, 'Clock position', const ['Top right', 'Top left', 'Bottom right'], playerClockPlacePref),
      _head('Picture'),
      _line<String>('Picture shape', pictures.keys.toList(), pictures.containsKey(p.picture) ? p.picture : pictures.keys.first, (k) => k, (v) => s.setPref(picturePref, v)),
      _line<double>('Zoom', pictureZooms, pictureZooms.contains(p.zoom) ? p.zoom : 1.0, (z) => '${z}x', (v) => s.setPref(zoomPref, '$v')),
      _head('Sound'),
      _line<String>('Audio language', langs.keys.toList(), s.pref(audioLanguagePref) ?? languageAuto, (k) => langs[k]!, (v) => s.setPref(audioLanguagePref, v)),
      _line<int>('Volume boost', boostSteps, boostSteps.contains(p.boostDb) ? p.boostDb : 0, (d) => d == 0 ? 'Off' : '+$d dB', (v) => s.setPref(boostPref, '$v')),
      _line<int>('Audio delay', delays, delays.contains(p.audioDelayMs) ? p.audioDelayMs : 0, (d) => '$d ms', (v) => s.setPref(audioDelayPref, '$v')),
      _onOff(s, 'Dolby and DTS passthrough', spdifFilmsPref, on: false),
    ];
  }

  // The subtitles' own lines, last, under a sample that stays in sight while they go by (the owner, 2026-12-25).
  List<Widget> _subtitleLines(Store s) {
    final look = s.subtitleStyle;
    final subLangs = languageChoices(stream: false);
    return [
      _head('Subtitles'),
      _line<String>('Subtitle language', subLangs.keys.toList(), s.pref(subtitleLanguagePref) ?? languageAuto, (k) => subLangs[k]!, (v) => s.setPref(subtitleLanguagePref, v)),
      _onOff(s, 'Subtitles on by themselves', subtitleAutoPref, on: false),
      _line<SubtitleFont>('Font', SubtitleFont.values, look.font, (f) => f.label, (v) => s.setPref(subtitleFontPref, v.name)),
      _onOff(s, 'Anime uses its own font', subtitleAnimeFontPref),
      _line<int>('Size', subtitleSizes, subtitleSizes.contains(look.size) ? look.size : defaultSubtitleSize, (v) => '$v', (v) => s.setPref(subtitleSizePref, '$v')),
      _line<String>('Color', subtitleColors.keys.toList(), look.color, (k) => k, (v) => s.setPref(subtitleColorPref, v)),
      _line<String>('Outline color', subtitleOutlines.keys.toList(), look.outline, (k) => k, (v) => s.setPref(subtitleOutlinePref, v)),
      _line<SubtitleEdge>('Outline', SubtitleEdge.values, look.edge, (e) => e.label, (v) => s.setPref(subtitleEdgePref, v.name)),
      _line<int>('Background box', subtitleBoxLevels, subtitleBoxLevels.contains(look.box) ? look.box : subtitleBoxLevels.last, (b) => b == 0 ? 'Off' : '$b%',
          (v) => s.setPref(subtitleBoxPref, '$v')),
      _line<int>('Position', [for (var v = subtitlePositionLeast; v <= 100; v += 5) v], ((look.position / 5).round() * 5).clamp(subtitlePositionLeast, 100),
          (v) => v == 100 ? 'Bottom' : '$v%', (v) => s.setPref(subtitlePositionPref, '$v')),
      const SizedBox(height: 24),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(onTap: widget.onClose, child: const ColoredBox(color: Color(0x55000000))),
      Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: const Color(0xF7101216),
          child: SizedBox(
            width: (MediaQuery.sizeOf(context).width * 0.36).clamp(440.0, 560.0),
            height: double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 12, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const SizedBox(width: 8),
                  Expanded(child: Text('Player settings', style: wt(22, w: FontWeight.w700))),
                  IconButton(onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, color: Colors.white)),
                ]),
                Expanded(
                  child: CustomScrollView(slivers: [
                    SliverList.list(children: _lines(s)),
                    const SliverPersistentHeader(pinned: true, delegate: _SampleBar()),
                    SliverList.list(children: _subtitleLines(s)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _SampleBar extends SliverPersistentHeaderDelegate {
  const _SampleBar();
  @override
  double get minExtent => 150;
  @override
  double get maxExtent => 150;
  @override
  bool shouldRebuild(_SampleBar old) => false;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      const ColoredBox(color: Color(0xFF101216), child: Padding(padding: EdgeInsets.fromLTRB(8, 12, 8, 8), child: SubtitleSample(height: 130, scale: 0.5)));
}

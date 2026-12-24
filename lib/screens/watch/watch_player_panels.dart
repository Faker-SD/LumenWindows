import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_next.dart';
import '../../core/addons/watch_filler.dart' show FillerKind;
import '../../core/addons/watch_subtitles.dart';
import '../../core/data/filler_data.dart';
import '../../core/data/player_prefs.dart' show ContentLanguage;
import '../../core/device.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_episodes.dart' show WatchFillerTag, WatchSeasons;
import 'watch_player_deck.dart';
import 'watch_subtitle_picker.dart' show SubtitlePicker;
import 'watch_subtitle_style.dart' show SubtitleTabs;

export '../../ui/subtitle_look.dart' show LiveSubtitles;

// The panels that slide in from the right over the picture: Sources, Episodes,
// Subtitles and Audio. More is in watch_player_more.dart.

enum WPanel { none, sources, episodes, subtitles, audio, more, settings }

/// 520 on a TV. On a PC 36% of the window, between 560 and 680.
double panelWidth(BuildContext c) => isTv ? 520 : (MediaQuery.sizeOf(c).width * 0.36).clamp(560.0, 680.0);

/// The panel's frame: it slides in from the right edge and holds a title.
class WatchPanel extends StatelessWidget {
  const WatchPanel({super.key, required this.title, required this.onClose, required this.child});
  final String title;
  final VoidCallback onClose;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 1, end: 0),
    duration: motion(context, W0.enter),
    curve: W0.curve,
    builder: (_, v, c) => FractionalTranslation(translation: Offset(v, 0), child: c),
    child: Container(
      width: panelWidth(context),
      decoration: const BoxDecoration(color: Color(0xFF16171D), borderRadius: BorderRadius.horizontal(left: Radius.circular(16))),
      padding: const EdgeInsets.fromLTRB(24, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: wt(20, w: FontWeight.w700))),
              if (!isTv) WRound(Icons.close_rounded, tip: 'Close (Esc)', size: 40, onTap: onClose),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// One pressable line in a panel.
class _Row extends StatelessWidget {
  const _Row({required this.child, required this.onTap, this.on = false, this.autofocus = false});
  final Widget child;
  final VoidCallback onTap;
  final bool on;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, right: 8),
    child: WFocus(
      onTap: onTap,
      autofocus: autofocus,
      radius: 12,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: on ? const Color(0x24FFFFFF) : (lit ? const Color(0x14FFFFFF) : Colors.transparent),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    ),
  );
}

Widget _tag(String text, {bool bright = false}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  decoration: BoxDecoration(color: bright ? W0.accent : const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(6)),
  child: Text(text, style: wt(11.5, w: FontWeight.w700, c: bright ? W0.onAccent : W0.text)),
);

/// Every stream found, best first, the locked ones last; with streams from more than one addon, chips to
/// show one addon's (the owner, 2026-12-21, as on the TV). Picking one keeps the place.
class SourcesPanel extends StatefulWidget {
  const SourcesPanel({super.key, required this.streams, required this.current, required this.onPick, required this.onClose});
  final List<WatchStream> streams;
  final WatchStream current;
  final ValueChanged<WatchStream> onPick;
  final VoidCallback onClose;
  @override
  State<SourcesPanel> createState() => _SourcesPanelState();
}

class _SourcesPanelState extends State<SourcesPanel> {
  String? _addon;

  @override
  Widget build(BuildContext context) {
    final current = widget.current, onPick = widget.onPick;
    final playable = [for (final s in widget.streams) if (s.playable) s];
    final addons = <String>[];
    for (final s in playable) {
      if (!addons.contains(s.addonName)) addons.add(s.addonName);
    }
    if (_addon != null && !addons.contains(_addon)) _addon = null;
    final shown = [for (final s in playable) if (_addon == null || s.addonName == _addon) s];
    final list = [...shown.where((s) => !lockedStream(s)), ...shown.where(lockedStream)];
    bool isNow(WatchStream s) => identical(s, current) || s.url == current.url;
    Widget chip(String label, String? a) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: wt(12.5, w: FontWeight.w700)),
        selected: _addon == a,
        showCheckmark: false,
        onSelected: (_) => setState(() => _addon = a),
      ),
    );
    return WatchPanel(
      title: 'Sources',
      onClose: widget.onClose,
      child: list.isEmpty
          ? Text('No other streams were found for this.', style: wt(15, c: W0.text2))
          : ListView(
              children: [
                if (addons.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [chip('All', null), for (final a in addons) chip(a, a)]),
                    ),
                  ),
                for (final s in list)
                  _Row(
                    on: isNow(s),
                    autofocus: isTv && isNow(s),
                    onTap: () => onPick(s),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 52, child: Align(alignment: Alignment.topLeft, child: _tag(s.quality == null ? '?' : qualityName(s.quality!)))),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600)),
                              for (final l in s.lines.take(2)) Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text2)),
                              Text(s.addonName, style: wt(12, c: W0.text3)),
                            ],
                          ),
                        ),
                        if (isNow(s)) _tag('Playing', bright: true) else if (s.instant) _tag('Instant'),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// The show's seasons and episodes. Picking one opens its streams.
class EpisodesPanel extends StatefulWidget {
  const EpisodesPanel({super.key, required this.meta, required this.current, required this.onPick, required this.onClose, this.watched = const {}, this.progress = const {}});
  final Meta? meta;
  final String current;

  /// Episodes seen to the end, marked as on the show's page.
  final Set<String> watched;

  /// How far into each episode started, from 0 to 1.
  final Map<String, double> progress;
  final ValueChanged<MetaVideo> onPick;
  final VoidCallback onClose;
  @override
  State<EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends State<EpisodesPanel> {
  late int _season = widget.meta?.videos.where((v) => v.id == widget.current).firstOrNull?.season ?? widget.meta?.seasons.firstOrNull ?? 1;

  @override
  Widget build(BuildContext context) {
    final m = widget.meta;
    if (m == null) return WatchPanel(title: 'Episodes', onClose: widget.onClose, child: Text('Loading episodes', style: wt(15, c: W0.text2)));
    final eps = m.videos.where((v) => v.season == _season).toList();
    return WatchPanel(
      title: 'Episodes',
      onClose: widget.onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m.seasons.length > 1) ...[WatchSeasons(seasons: m.seasons, picked: _season, bleed: 8, onPick: (s) => setState(() => _season = s)), const SizedBox(height: 14)],
          Expanded(
            child: FutureBuilder<Map<String, FillerKind>>(
              future: context.storeOnce.watchFiller(m),
              builder: (context, marks) => ListView(
              children: [
                for (final v in eps)
                  _Row(
                    on: v.id == widget.current,
                    autofocus: isTv && v.id == widget.current,
                    onTap: () => widget.onPick(v),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 124,
                            height: 70,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (v.thumbnail == null) WArtGap(m.name) else NetImage(v.thumbnail!, failed: WArtGap(m.name), cacheWidth: 248),
                                if (widget.watched.contains(v.id))
                                  Positioned(
                                    key: ValueKey('watch panel watched ${v.id}'),
                                    right: 6,
                                    top: 6,
                                    child: Semantics(
                                      label: 'Watched',
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: const BoxDecoration(color: W0.accent, shape: BoxShape.circle),
                                        child: const Icon(Icons.check_rounded, size: 14, color: W0.onAccent),
                                      ),
                                    ),
                                  )
                                else if (widget.progress[v.id] case final f? when f > 0)
                                  Positioned(
                                    key: ValueKey('watch panel bar ${v.id}'),
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: 3,
                                    child: ColoredBox(
                                      color: const Color(0x33FFFFFF),
                                      child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: f.clamp(0.0, 1.0), child: ColoredBox(color: progressTint(context))),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text([if (v.episode != null) 'E${v.episode}', if (v.title.isNotEmpty) v.title].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600)),
                              if (v.overview != null) Text(v.overview!, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text2)),
                            ],
                          ),
                        ),
                        if (marks.data?[v.id] case final f?) ...[const SizedBox(width: 8), WatchFillerTag(f, key: ValueKey('watch panel filler ${v.id}'))],
                        if (v.id == widget.current) ...[const SizedBox(width: 8), _tag('Playing', bright: true)],
                      ],
                    ),
                  ),
              ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtitle or audio tracks the stream holds. Subtitles start with Off.
class TracksPanel extends StatelessWidget {
  const TracksPanel({super.key, required this.title, required this.tracks, required this.current, required this.onPick, required this.onClose, this.offRow = false, required this.empty});
  final String title;
  final List<WTrack> tracks;
  final String? current;
  final ValueChanged<String?> onPick;
  final VoidCallback onClose;

  /// A first row that turns them off.
  final bool offRow;
  final String empty;
  @override
  Widget build(BuildContext context) {
    Widget row(String? id, String label) => _Row(
      on: current == id,
      autofocus: isTv && current == id,
      onTap: () => onPick(id),
      child: Row(
        children: [
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600))),
          if (current == id) const Icon(Icons.check_rounded, size: 20, color: W0.text),
        ],
      ),
    );
    return WatchPanel(
      title: title,
      onClose: onClose,
      child: ListView(
        children: [
          if (offRow) row(null, 'Off'),
          for (final t in tracks) row(t.id, t.label),
          if (tracks.isEmpty) Padding(padding: const EdgeInsets.only(top: 8, left: 14), child: Text(empty, style: wt(14, c: W0.text2))),
        ],
      ),
    );
  }
}

/// The stream's own subtitles and the addons', by language: the languages on
/// the left, the chosen one's choices on the right. The layout is in
/// watch_subtitle_picker.dart. A link is never shown, only the addon's name.
class SubtitlesPanel extends StatelessWidget {
  const SubtitlesPanel({super.key, required this.tracks, required this.current, required this.groups, required this.loading, required this.onPick, required this.onAddon, required this.onClose, this.wanted, this.anime = false});
  final List<WTrack> tracks;
  final String? current;
  final List<SubtitleGroup> groups;

  /// What plays is anime, so the Style tab says when its own font is in use.
  final bool anime;
  final bool loading;

  /// The person's own language, listed first.
  final ContentLanguage? wanted;
  final ValueChanged<String?> onPick;
  final ValueChanged<AddonSubtitle> onAddon;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => WatchPanel(
    title: 'Subtitles',
    onClose: onClose,
    child: SubtitleTabs(
      anime: anime,
      tracks: SubtitlePicker(tracks: tracks, current: current, groups: groups, loading: loading, wanted: wanted, onPick: onPick, onAddon: onAddon),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, SubtitleTrack, Track, Tracks;

import '../core/data/play_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import '../core/data/player_prefs.dart';

// How subtitles look is defined once, in ui/subtitle_look.dart.
export '../ui/subtitle_look.dart' show subtitleLook;

/// Puts back a channel's remembered audio and subtitles once tracks arrive.
/// Returns false while the stream has not listed its tracks yet.
bool applySavedTracks(Store s, Engine e, String id, Tracks t) {
  if (t.audio.where((a) => a.id != 'no' && a.id != 'auto').isEmpty) return false;
  final audio = s.pref('audio.$id');
  final pair = t.audio.map((x) => (x.id, x.language));
  final wanted = audio == null ? audioTrackToPick(pair, s.pref(audioLanguagePref)) : null;
  if (audio != null || wanted != null) {
    final a = t.audio.where((x) => audio != null ? trackKey(x.id, x.title, x.language) == audio : x.id == wanted).firstOrNull;
    if (a != null) e.player.setAudioTrack(a);
  }
  final subs = s.pref('subs.$id');
  if (subs == null) {
    final pick = subtitleToPick(t.subtitle.map((x) => (x.id, x.language)), s.pref(subtitleLanguagePref), auto: s.pref(subtitleAutoPref) == '1');
    final x = pick == null ? null : t.subtitle.where((x) => x.id == pick).firstOrNull;
    if (x != null) e.player.setSubtitleTrack(x);
  } else if (subs == 'off') {
    e.player.setSubtitleTrack(SubtitleTrack.no());
  } else {
    final x = t.subtitle.where((x) => trackKey(x.id, x.title, x.language) == subs).firstOrNull;
    if (x != null) e.player.setSubtitleTrack(x);
  }
  return true;
}


/// Picture shapes, done in Flutter. The video is drawn to a texture the size of
/// the frame, so libmpv's own panscan and keepaspect would have no effect.
const pictures = <String, (BoxFit, double?)>{
  'Fit': (BoxFit.contain, null),
  'Fill': (BoxFit.cover, null),
  'Stretch': (BoxFit.fill, null),
  '4:3': (BoxFit.contain, 4 / 3),
  '16:9': (BoxFit.contain, 16 / 9),
  '2.39:1': (BoxFit.contain, 2.39),
};

/// Remembers a track by what it is. Track numbers change between streams.
String trackKey(String id, String? title, String? language) => title == null && language == null ? id : '${language ?? ''}|${title ?? ''}';

String trackLabel(String id, String? title, String? language) {
  final s = [?title, ?language].join(' · ');
  return s.isEmpty ? 'Track $id' : s;
}

/// A short line over the picture, for what the player just did on its own.
class NotePill extends StatelessWidget {
  const NotePill(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: ShapeDecoration(color: Ink0.bg.withValues(alpha: 0.86), shape: squircle(12)),
    child: Text(text, style: ts(14)),
  );
}

class NextCard extends StatelessWidget {
  const NextCard({super.key, required this.title, required this.seconds, required this.onPlay, required this.onCancel, this.counts = true});
  final String title;
  final int seconds;

  /// False when the end of this episode will not start the next one.
  final bool counts;
  final VoidCallback onPlay;
  final VoidCallback onCancel;
  @override
  Widget build(BuildContext context) => Container(
    width: 340,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ink0.solid, borderRadius: BorderRadius.circular(16), border: Border.all(color: Ink0.line)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(counts ? 'Next episode in $seconds' : 'Next episode', style: ts(13, c: Ink0.dim)),
        const SizedBox(height: 4),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Action0('Play now', main: true, icon: Icons.play_arrow_rounded, onTap: onPlay),
            Action0('Cancel', onTap: onCancel),
          ],
        ),
      ],
    ),
  );
}

/// Offers another feed when a stream keeps freezing. The switch is the viewer's.
class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.name, required this.onSwitch, required this.onStay});
  final String name;
  final VoidCallback onSwitch;
  final VoidCallback onStay;
  @override
  Widget build(BuildContext context) => Container(
    width: 340,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: context.tone.solid, borderRadius: BorderRadius.circular(16), border: Border.all(color: Ink0.line)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('This stream keeps freezing', style: ts(13, c: Ink0.dim)),
        const SizedBox(height: 4),
        Text('Try $name?', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [Action0('Switch', main: true, onTap: onSwitch), Action0('Stay here', onTap: onStay)]),
      ],
    ),
  );
}

/// Shown when nothing worked, in plain words. Carries no stream details.
class FailCard extends StatelessWidget {
  const FailCard({super.key, required this.why, required this.onRetry, required this.onBack});
  final Diagnosis why;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 440,
      padding: const EdgeInsets.all(24),
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(why.title, style: ts(20, w: FontWeight.w600)),
          if (why.body.isNotEmpty) ...[const SizedBox(height: 8), Text(why.body, style: ts(14.5, c: Ink0.dim))],
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Action0('Try again', main: true, icon: Icons.refresh_rounded, onTap: onRetry),
              Action0('Back', onTap: onBack),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Live numbers for the stream. Polls only while it is open.
class StatsPanel extends StatefulWidget {
  const StatsPanel(this.e, {super.key, required this.onClose});
  final Engine e;
  final VoidCallback onClose;
  @override
  State<StatsPanel> createState() => _StatsPanelState();
}

class _StatsPanelState extends State<StatsPanel> {
  Timer? _t;
  Timer? _copiedOff;
  bool _copied = false;
  StreamStats _s = const StreamStats();

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _s.report()));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedOff?.cancel();
    _copiedOff = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _read() async {
    final s = await widget.e.stats();
    if (mounted) setState(() => _s = s);
  }

  @override
  void initState() {
    super.initState();
    _read();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _read());
  }

  @override
  void dispose() {
    _t?.cancel();
    _copiedOff?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: 320,
    padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
    decoration: ShapeDecoration(color: Ink0.bg.withValues(alpha: 0.86), shape: squircle(14)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text('Stream stats', style: ts(14, w: FontWeight.w500))),
            if (!isTv) IconButton(tooltip: 'Close (I)', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, size: 18, color: Ink0.dim)),
          ],
        ),
        for (final (name, value) in _s.rows())
          Padding(
            padding: const EdgeInsets.only(right: 8, top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 130, child: Text(name, style: ts(13, c: Ink0.dim))),
                Expanded(child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13))),
              ],
            ),
          ),
        // A TV has nowhere to paste it.
        if (!isTv) ...[
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: Tag(_copied ? 'Copied' : 'Copy diagnostics', icon: _copied ? Icons.check_rounded : Icons.copy_rounded, onTap: _copy)),
        ],
      ],
    ),
  );
}

/// Everything that does not need a button of its own.
class MorePanel extends StatelessWidget {
  const MorePanel({
    super.key,
    required this.e,
    required this.store,
    required this.channel,
    required this.home,
    required this.picture,
    required this.zoom,
    required this.statsOn,
    required this.onPicture,
    required this.onZoom,
    required this.within,
    required this.onWithin,
    required this.onPrevious,
    required this.onStar,
    required this.onStats,
    required this.onMulti,
    required this.onFeed,
    required this.onChanged,
    required this.onClose,
  });

  final Engine e;
  final Store store;
  final String? channel;

  /// The channel choices are remembered against.
  final String? home;
  final String picture;
  final double zoom;
  final bool statsOn;
  final ValueChanged<String> onPicture;
  final ValueChanged<double> onZoom;
  /// The list channel up and down keep to, and the way to change it.
  final String within;
  final VoidCallback? onWithin;
  final VoidCallback? onPrevious;
  final VoidCallback onStar;
  final VoidCallback onStats;
  final VoidCallback onMulti;
  final ValueChanged<String> onFeed;
  final VoidCallback onChanged;
  final VoidCallback onClose;

  KeyEventResult _key(FocusNode n, KeyEvent k) {
    if (k is KeyUpEvent) return KeyEventResult.ignored;
    final at = FocusManager.instance.primaryFocus;
    if (k.logicalKey == LogicalKeyboardKey.arrowDown) {
      at?.nextFocus();
    } else if (k.logicalKey == LogicalKeyboardKey.arrowUp) {
      at?.previousFocus();
    } else if (isBack(k.logicalKey)) {
      onClose();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _pickAudio(AudioTrack t) {
    e.player.setAudioTrack(t);
    if (home != null) store.setPref('audio.$home', trackKey(t.id, t.title, t.language));
    onChanged();
  }

  void _pickSub(SubtitleTrack t) {
    e.player.setSubtitleTrack(t);
    if (home != null) store.setPref('subs.$home', t.id == 'no' ? 'off' : trackKey(t.id, t.title, t.language));
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final starred = channel != null && store.item(channel!)?['starred'] == 1;
    final heights = <int>{for (final v in e.variants) if (v.height > 0) v.height};
    // A scope of its own, so arrow keys never reach the hidden controls behind it.
    return FocusScope(
      child: Focus(
        // A remote lands on the first row rather than on this wrapper.
        autofocus: !isTv,
        canRequestFocus: !isTv,
        onKeyEvent: _key,
        child: Container(
          color: Colors.transparent,
          child: StreamBuilder<Track>(
          stream: e.player.stream.track,
          builder: (_, _) => StreamBuilder<Tracks>(
            stream: e.player.stream.tracks,
            builder: (_, _) {
              final st = e.player.state;
              final audio = st.tracks.audio.where((t) => t.id != 'no' && t.id != 'auto').toList();
              final subs = st.tracks.subtitle.where((t) => t.id != 'no' && t.id != 'auto').toList();
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('More', style: ts(18, w: FontWeight.w600))),
                      if (!isTv) IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 20, color: Ink0.dim)),
                    ],
                  ),
                  if (channel != null) ...[
                    _Row(Icons.swap_vert_rounded, 'Channel + and -: $within', null, onWithin),
                    _Row(Icons.history_rounded, 'Previous channel', isTv ? null : 'Backspace', onPrevious),
                    _Row(starred ? Icons.star_rounded : Icons.star_outline_rounded, starred ? 'Starred' : 'Star', isTv ? null : 'Ctrl D', onStar),
                    _Row(Icons.grid_view_rounded, 'Open in Multi', null, onMulti),
                  ],
                  _Row(Icons.insights_rounded, statsOn ? 'Hide stream stats' : 'Stream stats', isTv ? null : 'I', onStats),
                  const _Head('Picture'),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final m in pictures.keys) Tag(m, on: m == picture, onTap: () => onPicture(m))]),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final z in pictureZooms) Tag('${(z * 100).round()}%', on: z == zoom, onTap: () => onZoom(z))]),
                  if (home != null) const _Hint('Kept for this channel.'),
                  if (audio.length > 1) ...[
                    const _Head('Audio'),
                    for (final t in audio) _Pick(trackLabel(t.id, t.title, t.language), st.track.audio == t, () => _pickAudio(t)),
                  ],
                  if (subs.isNotEmpty) ...[
                    const _Head('Subtitles'),
                    _Pick('Off', st.track.subtitle.id == 'no', () => _pickSub(SubtitleTrack.no())),
                    for (final t in subs) _Pick(trackLabel(t.id, t.title, t.language), st.track.subtitle == t, () => _pickSub(t)),
                  ],
                  if (home != null && (audio.length > 1 || subs.isNotEmpty)) const _Hint('Sound and subtitles are kept for this channel too.'),
                  if (heights.isNotEmpty) ...[
                    const _Head('Quality'),
                    _Pick('Best', e.pinnedHeight == null && !e.allTracks, () => _quality(null)),
                    for (final h in heights) _Pick(e.variants.firstWhere((v) => v.height == h).label, e.pinnedHeight == h, () => _quality(h)),
                    _Pick('All tracks, slower start', e.allTracks, () => _quality(null, all: true)),
                  ],
                  if (channel != null) ..._feeds(),
                  const _Head('Buffer'),
                  Wrap(spacing: 6, children: [for (final b in BufferSize.values) Tag(b.label, on: b == e.buffer, onTap: () => _buffer(b))]),
                  const SizedBox(height: 6),
                  Text(e.buffer.hint, style: ts(12.5, c: Ink0.faint)),
                ],
              );
            },
          ),
        ),
        ),
      ),
    );
  }

  List<Widget> _feeds() {
    final list = store.feeds(channel!);
    if (list.isEmpty) return const [];
    return [
      const _Head('Other feeds'),
      for (final Row0 f in list) _Pick([f['name'], ?f['quality']].join(' · '), false, () => onFeed(f['id'] as String)),
    ];
  }

  Future<void> _quality(int? h, {bool all = false}) async {
    await e.setQuality(h, all: all);
    onChanged();
  }

  Future<void> _buffer(BufferSize b) async {
    await e.setBuffer(b);
    store.setPref('player.buffer', b.name);
    onChanged();
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: ts(12.5, c: Ink0.faint)));
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(text, style: ts(12.5, w: FontWeight.w500, c: Ink0.faint)));
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.label, this.keys, this.onTap);
  final IconData icon;
  final String label;
  final String? keys;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card0(
    onTap: onTap,
    color: Colors.transparent,
    radius: 10,
    pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    child: Row(
      children: [
        Icon(icon, size: 19, color: onTap == null ? Ink0.faint : Ink0.dim),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: ts(14.5, c: onTap == null ? Ink0.faint : Ink0.text))),
        if (keys != null) Text(keys!, style: ts(12, c: Ink0.faint)),
      ],
    ),
  );
}

class _Pick extends StatelessWidget {
  const _Pick(this.label, this.on, this.onTap);
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card0(
    onTap: onTap,
    color: Colors.transparent,
    radius: 10,
    pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis, style: ts(14, c: on ? context.accent : Ink0.text))),
        if (on) Icon(Icons.check_rounded, size: 18, color: context.accent),
      ],
    ),
  );
}

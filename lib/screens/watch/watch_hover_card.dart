import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/data/watch_library_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_go.dart';
import 'watch_hero.dart';
import 'watch_next.dart';
import 'watch_preview.dart';

/// [m]'s full details, kept by the store, or null while they come or when no
/// addon has them. A [Meta] with its episodes is used as it is. Shared with
/// the poster's warm-up and the preview while on their way.
Future<Meta?> watchFullMeta(Store s, MetaPreview m) => watchMetaShared(s, m);

/// What Play says on a card or banner, from [full] when it has come: Resume,
/// Play, or the episode it starts, such as "Play S1 E1".
String watchPlayLabel(Store s, MetaPreview m, Meta? full) {
  if (full == null || m.type == 'movie' || full.videos.isEmpty) {
    final p = s.watchProgress(m.type, m.id);
    return m.type == 'movie' && p != null && !p.done ? 'Resume' : 'Play';
  }
  final next = watchNextFor(s, full);
  if (next.label != 'Play') return next.label;
  final v = full.videos.where((v) => v.id == next.videoId).firstOrNull;
  return v?.season == null || v?.episode == null ? 'Play' : 'Play S${v!.season} E${v.episode}';
}

/// The line under a card's keys: the IMDb score on a small gold tag, the year,
/// the age rating, the seasons or the running time, and the picture quality
/// when a ready stream already said it.
class WatchCardFacts extends StatelessWidget {
  const WatchCardFacts(this.m, {super.key, this.full, this.quality, this.size = 14});
  final MetaPreview m;
  final Meta? full;
  final int? quality;
  final double size;

  @override
  Widget build(BuildContext context) {
    final full = this.full;
    final seasons = full == null ? 0 : full.seasons.where((s) => s > 0).length;
    final length = m.type == 'movie' ? full?.runtime : (seasons > 0 ? '$seasons ${seasons == 1 ? 'Season' : 'Seasons'}' : null);
    final q = quality;
    final sharp = q == null ? null : (q >= 2160 ? '4K' : (q >= 720 ? 'HD' : null));
    Widget boxed(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: W0.text3),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: wt(size - 2, w: FontWeight.w600, c: W0.text2),
      ),
    );
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (m.imdbRating case final r?)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: W0.rating, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  'IMDb',
                  style: wt(size - 3, w: FontWeight.w800, c: const Color(0xFF111111)),
                ),
              ),
              const SizedBox(width: 6),
              Text(r, style: wt(size, w: FontWeight.w700)),
            ],
          ),
        if (m.releaseInfo case final y?) Text(y, style: wt(size, c: W0.text2)),
        if (full?.certification case final c?) boxed(c),
        if (length != null) Text(length, style: wt(size, c: W0.text2)),
        if (sharp != null) boxed(sharp),
      ],
    );
  }
}

/// The picture a hover card shows for [m]: its wide one, else its poster.
String? watchCardArt(MetaPreview m) => webArt(watchArt(watchSolidArt(m.background), wide: true)) ?? webArt(watchArt(m.poster));

/// The card that grows over a poster after the pointer rests on it on a PC:
/// the title's wide picture with its logo, where a muted preview fades in,
/// then Play and Save to Library, then its facts, genres and a
/// short description. What the list already said shows at once; the rest
/// fills in when the full details come. A click anywhere else on it opens
/// the title's page.
class WatchHoverCard extends StatefulWidget {
  const WatchHoverCard(this.m, {super.key, required this.onOpen, required this.onLeave, required this.onHover, this.from});
  final MetaPreview m;

  /// More info: the title's page.
  final VoidCallback onOpen;

  /// Closes the card, as Play opens the player.
  final VoidCallback onLeave;
  final ValueChanged<bool> onHover;

  /// The poster's size, so the card grows out of it.
  final Size? from;

  @override
  State<WatchHoverCard> createState() => _WatchHoverCardState();
}

class _WatchHoverCardState extends State<WatchHoverCard> {
  late final Future<Meta?> _loading = watchFullMeta(context.storeOnce, widget.m);
  Meta? _full;
  bool _clip = false;
  int? _quality;

  MetaPreview get _m => _full ?? widget.m;

  @override
  void initState() {
    super.initState();
    unawaited(
      _loading.then((m) {
        if (mounted && m != null) setState(() => _full = m);
      }),
    );
  }

  Future<void> _play() async {
    final s = context.storeOnce;
    final series = widget.m.type != 'movie';
    final full = _full ?? (series ? await _loading : null);
    if (!mounted) return;
    // A series with no episodes known yet: its page says why.
    if (series && (full == null || full.videos.isEmpty)) return widget.onOpen();
    watchPlay(context, widget.m.type, widget.m.id, videoId: full == null || !series ? null : watchNextFor(s, full).videoId);
    widget.onLeave();
  }

  void _save() {
    final s = context.storeOnce;
    s.inLibrary(widget.m.type, widget.m.id) ? s.removeFromLibrary(widget.m.type, widget.m.id) : s.saveToLibrary(_m);
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    final store = context.store;
    final saved = store.inLibrary(m.type, m.id);
    final url = watchCardArt(m);
    final art = WArtGap(m.name, big: true);
    final grow = widget.from == null ? 0.9 : (widget.from!.width / watchCardWidthOf(context)).clamp(0.3, 1.0);
    final sound = watchPreviews.sound;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, const Duration(milliseconds: 280)),
        curve: W0.curve,
        builder: (_, v, child) => Opacity(
          opacity: (v * 2).clamp(0, 1),
          child: Transform.scale(
            scale: grow + (1 - grow) * v,
            // A click anywhere but its keys opens the title's page.
            child: Semantics(
              label: 'More info',
              button: true,
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onOpen, child: child),
            ),
          ),
        ),
        child: Container(
          key: const ValueKey('watch hover card'),
          width: watchCardWidthOf(context),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1C),
            borderRadius: BorderRadius.circular(W0.cardR),
            border: Border.all(color: const Color(0x14FFFFFF)),
            boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 60, offset: Offset(0, 24))],
          ),
          // A short window can't hold the whole card, and it must not spill.
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      url == null ? art : NetImage(url, failed: art, frameBuilder: (_, child, frame, _) => frame == null ? art : child),
                      WatchPreviewClip(widget.m, onShowing: (on) => setState(() => _clip = on), onQuality: (q) => setState(() => _quality = q)),
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)], stops: [.5, 1]),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 18,
                        right: 72,
                        bottom: 16,
                        child: Align(alignment: Alignment.bottomLeft, child: WTitleMark(m, size: 26, logoHeight: 60)),
                      ),
                      if (_clip)
                        Positioned(
                          right: 14,
                          bottom: 14,
                          child: WRound(
                            sound ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            tip: sound ? 'Mute' : 'Sound on',
                            size: 40,
                            onTap: () => setState(() => watchPreviews.setSound(!sound)),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: WPlayPill(watchPlayLabel(store, widget.m, _full), textSize: 15, onTap: () => unawaited(_play()))),
                          const SizedBox(width: 10),
                          WRound(saved ? Icons.check_rounded : Icons.add_rounded, tip: saved ? 'Remove from Library' : 'Save to Library', size: 44, onTap: _save),
                        ],
                      ),
                      const SizedBox(height: 14),
                      WatchCardFacts(m, full: _full, quality: _quality),
                      if (m.genres.isNotEmpty) ...[const SizedBox(height: 8), Text(m.genres.take(3).join(' · '), style: wt(14, c: W0.text2))],
                      if (m.description != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          m.description!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: wt(14, c: const Color(0xFFCFCFCF), height: 1.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's width, never wider than the window allows.
double watchCardWidthOf(BuildContext c) => (MediaQuery.sizeOf(c).width - 32).clamp(0, watchHoverWidth);

/// The hover card's widest, on a PC.
const watchHoverWidth = 420.0;

/// The words of a TV's banner for [m]: its logo, the same facts a PC's hover
/// card shows once its details come, its genres and a short description.
class WatchTvBanner extends StatefulWidget {
  const WatchTvBanner(this.m, {super.key});
  final MetaPreview m;
  @override
  State<WatchTvBanner> createState() => _WatchTvBannerState();
}

class _WatchTvBannerState extends State<WatchTvBanner> {
  Meta? _full;

  @override
  void initState() {
    super.initState();
    unawaited(
      watchFullMeta(context.storeOnce, widget.m).then((m) {
        if (mounted && m != null) setState(() => _full = m);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _full ?? widget.m;
    return WatchHeroText(
      m,
      tv: true,
      facts: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WatchCardFacts(m, full: _full),
          if (m.genres.isNotEmpty) ...[const SizedBox(height: 6), Text(m.genres.take(3).join(' · '), style: wt(14, c: W0.text2))],
        ],
      ),
    );
  }
}

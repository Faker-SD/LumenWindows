import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_filler.dart';
import '../../ui/art.dart' show EdgeClip, Strip0;
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_streams_ahead.dart';

/// A season's name on its tab.
String seasonName(int s) => s == 0 ? 'Specials' : 'Season $s';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Mar 3, 2026" from an addon's release date, or null when it is not a date.
String? releasedOn(String? raw) {
  final d = raw == null ? null : DateTime.tryParse(raw);
  if (d == null) return null;
  final u = d.toUtc();
  return '${_months[u.month - 1]} ${u.day}, ${u.year}';
}

/// "2h 4m" or "52m" from an addon's "124 min". Anything else passes through.
String? shortRuntime(String? raw) {
  final r = raw?.trim();
  if (r == null || r.isEmpty) return null;
  final m = RegExp(r'^(\d+)\s*(m|min|mins|minutes)?$', caseSensitive: false).firstMatch(r);
  if (m == null) return r;
  final n = int.parse(m[1]!);
  if (n < 60) return '${n}m';
  return n % 60 == 0 ? '${n ~/ 60}h' : '${n ~/ 60}h ${n % 60}m';
}

/// TMDB pictures come in sizes. An episode card needs a small one.
/// An episode's still, at the size its card draws it.
String? watchStillArt(String? url) => webArt(url?.replaceFirst('/original/', '/w500/'));

/// A season tile's size: 130x195, or 140x210 from a 1440 wide window.
Size _tileSize(BuildContext context) => MediaQuery.sizeOf(context).width >= 1440 ? const Size(140, 210) : const Size(130, 195);

/// The season tabs: picked is white with dark words, the rest quiet. On a TV,
/// resting on a tab for a moment picks it, as Nuvio does.
/// On a PC with art for them, the seasons are poster tiles as on Nuvio's
/// desktop page: each season's own poster, or the show's, with its name under
/// it and a ring in the accent on the picked one. A mouse can drag the row.
class WatchSeasons extends StatefulWidget {
  const WatchSeasons({super.key, required this.seasons, required this.picked, required this.onPick, this.posters = const {}, this.poster, this.onNear, this.bleed});
  final List<int> seasons;

  /// How far left of the row a card may still draw, as far as its page or
  /// panel edge. The page's side gutter when null.
  final double? bleed;
  final int picked;
  final ValueChanged<int> onPick;

  /// Each season's own poster, by its number.
  final Map<int, String> posters;

  /// The show's poster, for a season with none of its own.
  final String? poster;

  /// Told when the pointer rests on a season or focus reaches it, a moment
  /// before it is likely picked, so its episodes' pictures can start loading.
  final ValueChanged<int>? onNear;
  @override
  State<WatchSeasons> createState() => _WatchSeasonsState();
}

class _WatchSeasonsState extends State<WatchSeasons> {
  final _nodes = <int, FocusNode>{};
  Timer? _rest;

  FocusNode _node(int s) => _nodes[s] ??= FocusNode(debugLabel: 'watch season $s');

  @override
  void dispose() {
    _rest?.cancel();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _focused(int s, bool on) {
    _rest?.cancel();
    if (on) widget.onNear?.call(s);
    if (!on || !isTv || s == widget.picked) return;
    _rest = Timer(const Duration(milliseconds: 150), () {
      if (mounted && _node(s).hasFocus) widget.onPick(s);
    });
  }

  void _hovered(int s, bool on) {
    if (on) widget.onNear?.call(s);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = !isTv && (widget.posters.isNotEmpty || webArt(widget.poster) != null);
    return tiles ? _tiles(context) : _chips(context);
  }

  // Built as it scrolls, so a show with many seasons costs no more than a few.
  Widget _row({required double height, required double gap, required EdgeInsets pad, required Widget Function(int s) tab, double? arrowsAt}) => SizedBox(
    height: height,
    child: EdgeClip(
      left: widget.bleed ?? W0.side(context),
      child: Strip0.list(
        wheel: false,
        arrowsAt: arrowsAt,
        builder: (c) => ListView.builder(
          controller: c,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: pad,
          itemCount: widget.seasons.length,
          itemBuilder: (_, i) => Padding(
            padding: EdgeInsets.only(right: gap),
            child: tab(widget.seasons[i]),
          ),
        ),
      ),
    ),
  );

  Widget _tiles(BuildContext context) {
    final size = _tileSize(context);
    final (w, h) = (size.width, size.height);
    final accent = wlook(context).accent.color;
    // Decoded at the tile's own size on this screen, with room for the hover lift.
    final decode = (w * 1.04 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return _row(
      height: h + 50,
      // On the middle of the tiles, which start 6 down.
      arrowsAt: 6 + h / 2,
      gap: 14,
      pad: EdgeInsets.only(right: W0.side(context), top: 6),
      tab: (s) => SizedBox(
        width: w,
        child: WFocus(
          focusNode: _node(s),
          onTap: () => widget.onPick(s),
          onHover: (v) => _hovered(s, v),
          onFocus: (v) => _focused(s, v),
          ring: false,
          grow: 1.04,
          builder: (_, lit) {
            final on = s == widget.picked;
            final url = webArt(widget.posters[s] ?? widget.poster);
            final gap = WArtGap(seasonName(s));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  key: ValueKey('watch season tile $s'),
                  duration: motion(context, W0.focus),
                  width: w,
                  height: h,
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(W0.posterR),
                    border: Border.all(color: on ? accent : (lit ? W0.text2 : Colors.transparent), width: 2),
                  ),
                  decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(W0.posterR)),
                  child: url == null ? gap : NetImage(url, fit: BoxFit.cover, cacheWidth: decode, failed: gap),
                ),
                const SizedBox(height: 8),
                Text(
                  seasonName(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(17, w: on ? FontWeight.w700 : FontWeight.w500, c: on || lit ? W0.text : W0.text2),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _chips(BuildContext context) => _row(
    height: 44,
    gap: 10,
    pad: EdgeInsets.only(right: W0.side(context)),
    tab: (s) => Center(
      child: WFocus(
        focusNode: _node(s),
        onTap: () => widget.onPick(s),
        onHover: (v) => _hovered(s, v),
        onFocus: (v) => _focused(s, v),
        radius: 20,
        grow: 1.04,
        builder: (_, lit) {
          final on = s == widget.picked;
          return AnimatedContainer(
            duration: motion(context, W0.focus),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(color: on ? W0.accent : (lit ? W0.variant : W0.card), borderRadius: BorderRadius.circular(20)),
            child: Text(
              seasonName(s),
              style: wt(15, w: FontWeight.w600, c: on ? W0.onAccent : (lit ? W0.text : W0.text2)),
            ),
          );
        },
      ),
    ),
  );
}

const _cardW = 360.0;
const _picH = 202.0;
const _cardGap = 16.0;

/// How tall the row of episode cards is: the picture, a title, two lines and the date.
const episodeRowHeight = 318.0;

/// How wide an episode's picture is decoded on this screen, with room for the hover lift.
int _decode(BuildContext context) => (_cardW * 1.02 * MediaQuery.devicePixelRatioOf(context)).ceil();

/// Starts loading the pictures of the episodes that would show first in a
/// row of [episodes], so picking their season paints them at once.
void warmEpisodes(BuildContext context, List<MetaVideo> episodes) {
  final shown = (MediaQuery.sizeOf(context).width / (_cardW + _cardGap)).ceil() + 1;
  final width = _decode(context);
  for (final v in episodes.take(shown)) {
    if (watchStillArt(v.thumbnail) case final url?) warmNetImage(context, url, cacheWidth: width);
  }
}

/// A sideways row of one season's episodes. A card opens that episode's
/// streams, one already started shows how far it got, and a finished one
/// shows a check. Right-click, a long press or the menu key opens [onMenu].
/// A mouse can drag the row; only the cards in view are built.
class WatchEpisodes extends StatelessWidget {
  const WatchEpisodes({super.key, required this.episodes, this.runtime, this.onOpen, this.progress = const {}, this.watched = const {}, this.filler = const {}, this.aired, this.onMenu});
  final List<MetaVideo> episodes;

  /// Episodes Anime Filler List marks, by id.
  final Map<String, FillerKind> filler;

  /// The ids of the episodes that are out. The rest say when they come. All
  /// are taken as out when null.
  final Set<String>? aired;

  /// The show's runtime, which addons give once for every episode.
  final String? runtime;
  final ValueChanged<MetaVideo>? onOpen;

  /// How far each started episode got, from 0 to 1, by its id.
  final Map<String, double> progress;

  /// The finished episodes' ids.
  final Set<String> watched;

  /// Opens an episode's menu under [at].
  final void Function(MetaVideo v, BuildContext at)? onMenu;
  @override
  Widget build(BuildContext context) {
    final time = shortRuntime(runtime);
    final decode = _decode(context);
    return SizedBox(
      height: episodeRowHeight,
      child: EdgeClip(
        left: W0.side(context),
        child: Strip0.list(
          wheel: false,
          // On the pictures' middle, not the whole card with its words.
          arrowsAt: _picH / 2,
          builder: (c) => ListView.builder(
            controller: c,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsets.only(right: W0.side(context)),
            // Every card is the same width, so the row lays out without measuring each.
            itemExtent: _cardW + _cardGap,
            itemCount: episodes.length,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(right: _cardGap),
              child: _EpisodeCard(episodes[i], runtime: time, decode: decode, done: progress[episodes[i].id], watched: watched.contains(episodes[i].id), filler: filler[episodes[i].id], coming: !(aired?.contains(episodes[i].id) ?? true), onOpen: onOpen, onMenu: onMenu),
            ),
          ),
        ),
      ),
    );
  }
}

/// While a series' details are on their way: the seasons and the episodes'
/// shapes at their own sizes, so nothing moves when they land.
class WatchEpisodesWaiting extends StatelessWidget {
  const WatchEpisodesWaiting({super.key, required this.head, required this.gap});

  /// The size of the Seasons heading, and the room under it, as the page's own.
  final double head;
  final double gap;
  @override
  Widget build(BuildContext context) {
    Widget box(double w, double h, {double r = W0.posterR}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(r)),
    );
    Widget row(double height, double extent, Widget item) => SizedBox(
      height: height,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemExtent: extent,
        itemCount: 8,
        itemBuilder: (_, _) => Align(alignment: Alignment.topLeft, child: item),
      ),
    );
    final tile = _tileSize(context);
    return Column(
      key: const ValueKey('watch episodes waiting'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Seasons',
          style: wt(head, w: FontWeight.w700, c: W0.text3),
        ),
        SizedBox(height: gap),
        if (isTv) row(44, 130, box(116, 38, r: 20)) else row(tile.height + 50, tile.width + 14, Padding(padding: const EdgeInsets.only(top: 6), child: box(tile.width, tile.height))),
        const SizedBox(height: 16),
        row(episodeRowHeight, _cardW + _cardGap, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [box(_cardW, _picH), const SizedBox(height: 12), box(_cardW * 0.6, 14, r: 6), const SizedBox(height: 10), box(_cardW * 0.9, 11, r: 5)])),
      ],
    );
  }
}

class _EpisodeCard extends StatefulWidget {
  const _EpisodeCard(this.v, {required this.decode, this.runtime, this.done, this.watched = false, this.filler, this.coming = false, this.onOpen, this.onMenu});
  final MetaVideo v;
  final FillerKind? filler;

  /// Not out yet: the card says when it comes.
  final bool coming;
  final int decode;
  final String? runtime;
  final double? done;
  final bool watched;
  final ValueChanged<MetaVideo>? onOpen;
  final void Function(MetaVideo v, BuildContext at)? onMenu;
  @override
  State<_EpisodeCard> createState() => _EpisodeCardState();
}

class _EpisodeCardState extends State<_EpisodeCard> {
  late final _node = FocusNode(debugLabel: 'watch episode ${widget.v.id}');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final name = v.title.isNotEmpty ? v.title : (v.episode != null ? 'Episode ${v.episode}' : 'Episode');
    final when = releasedOn(v.released);
    final line = [?widget.runtime, if (widget.coming) 'Coming ${when ?? 'soon'}' else ?when].join(' · ');
    final thumb = watchStillArt(v.thumbnail);
    final menu = widget.onMenu;
    final card = SizedBox(
      width: _cardW,
      child: WFocus(
        focusNode: _node,
        onTap: () => widget.onOpen?.call(v),
        ring: false,
        grow: 1.02,
        builder: (_, lit) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: motion(context, W0.focus),
              height: _picH,
              width: _cardW,
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(W0.posterR),
                border: Border.all(color: lit ? W0.text : Colors.transparent, width: 2),
              ),
              decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(W0.posterR)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb != null) NetImage(thumb, cacheWidth: widget.decode, failed: WArtGap(name)) else WArtGap(name),
                  if (v.episode != null || widget.filler != null)
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (v.episode != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(6)),
                              child: Text('EPISODE ${v.episode}', style: wt(11, w: FontWeight.w700, spacing: 0.9)),
                            ),
                          if (widget.filler case final f?) ...[if (v.episode != null) const SizedBox(width: 6), WatchFillerTag(f, key: ValueKey('watch episode filler ${v.id}'))],
                        ],
                      ),
                    ),
                  if (widget.watched)
                    Positioned(
                      key: ValueKey('watch episode watched ${v.id}'),
                      right: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: W0.accent, borderRadius: BorderRadius.circular(6)),
                        child: Text('WATCHED', style: wt(11, c: W0.onAccent, w: FontWeight.w700, spacing: 0.9)),
                      ),
                    )
                  else if (widget.done case final f? when f > 0)
                    Positioned(
                      key: ValueKey('watch episode bar ${v.id}'),
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 5,
                      child: ColoredBox(
                        color: const Color(0x33FFFFFF),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: f,
                          child: ColoredBox(color: progressTint(context)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: wt(16, w: FontWeight.w700),
            ),
            if (v.overview != null) ...[
              const SizedBox(height: 4),
              Text(
                v.overview!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: wt(13.5, c: W0.text2, height: 1.45),
              ),
            ],
            if (line.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: wt(12.5, c: widget.coming ? W0.rating : W0.text3, w: widget.coming ? FontWeight.w600 : FontWeight.w400),
              ),
            ],
          ],
        ),
      ),
    );
    // Resting on an episode starts asking for its streams.
    Widget ahead(Widget child) => StreamsAhead(type: 'series', id: v.id, videoId: v.id, child: child);
    if (menu == null) return ahead(card);
    return ahead(
      Builder(
        builder: (at) => TvMenu(
          onMenu: () => menu(v, at),
          child: GestureDetector(onSecondaryTap: () => menu(v, at), onLongPress: isTv ? null : () => menu(v, at), child: card),
        ),
      ),
    );
  }
}

/// Filler, or part filler, as Anime Filler List marks an episode: a small
/// tag in the warm color ratings use, beside the episode's number.
class WatchFillerTag extends StatelessWidget {
  const WatchFillerTag(this.kind, {super.key});
  final FillerKind kind;
  @override
  Widget build(BuildContext context) => Semantics(
    label: fillerLabel(kind),
    child: ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(6)),
        child: Text(fillerLabel(kind).toUpperCase(), style: wt(11, w: FontWeight.w700, spacing: 0.9, c: W0.rating)),
      ),
    ),
  );
}

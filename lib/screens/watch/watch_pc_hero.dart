import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_hero.dart';
import 'watch_hover_card.dart' show watchFullMeta;

/// How far down the window the banner's picture reaches: behind the first row too, fading as it goes (the owner,
/// 2026-12-26). Never shorter than the banner.
double watchHeroArtHeight(Size window, double banner) => math.max(banner, math.min(window.height, window.width * 9 / 16));

/// The PC banner: the first row's titles in turn, every 8 s, holding still
/// while the pointer is over it.
class PcHero extends StatefulWidget {
  const PcHero({super.key, required this.items, required this.height, required this.onOpen, this.side = 64});
  final List<MetaPreview> items;
  final double height;
  final double side;
  final ValueChanged<MetaPreview> onOpen;
  @override
  State<PcHero> createState() => _PcHeroState();
}

class _PcHeroState extends State<PcHero> {
  static const _every = Duration(seconds: 8);
  int _at = 0;
  bool _over = false;
  Timer? _turn;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _turn?.cancel();
    super.dispose();
  }

  // The next title's logo and picture load while this one shows, so it comes in whole: a logo rather than
  // letters, and a picture that fades in rather than pops.
  void _warm(MetaPreview next) {
    void load() {
      if (titleLogo(next) case final logo? when mounted) warmNetImage(context, logo);
    }

    load();
    final art = watchBackdropArt(context, next);
    if (art.url case final url?) warmNetImage(context, url, cacheWidth: art.width);
    unawaited(findTitleLogo(context.storeOnce, next).then((found) => found ? load() : null));
  }

  void _step(int by) => _go((_at + by + widget.items.length) % widget.items.length);

  /// To title [i], which then gets its whole 8 seconds.
  void _go(int i) {
    _start();
    setState(() => _at = i);
  }

  void _start() {
    _turn?.cancel();
    _turn = Timer.periodic(_every, (_) {
      if (!_over && mounted && widget.items.length > 1) setState(() => _at = (_at + 1) % widget.items.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return SizedBox(height: widget.height);
    final m = items[_at % items.length];
    _warm(items[(_at + 1) % items.length]);
    final window = MediaQuery.sizeOf(context);
    final scale = watchHeroScale(window.width);
    final wb = window.width / scale;
    final textW = math.max(wb * 0.44, math.min(wb - widget.side * 2, 460.0));
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // past the banner's own foot, behind the row under it
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: watchHeroArtHeight(window, widget.height),
              child: IgnorePointer(child: RepaintBoundary(child: WatchBackdrop(m, deep: true))),
            ),
            Positioned(
              left: widget.side,
              bottom: 44,
              width: textW * scale,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  width: textW,
                  child: AnimatedSwitcher(
                    duration: motion(context, const Duration(milliseconds: 500)),
                    layoutBuilder: (now, old) => Stack(alignment: Alignment.bottomLeft, children: [...old, ?now]),
                    child: KeyedSubtree(
                      key: ValueKey(m.id),
                      child: _Words(m, onOpen: widget.onOpen),
                    ),
                  ),
                ),
              ),
            ),
            // arrows at its sides, as on Home (the owner, 2026-12-02); only with the mouse on the banner, and
            // higher than the title's logo, which the left one sat on (2026-12-26)
            if (items.length > 1)
              for (final (left, step) in [(true, -1), (false, 1)])
                Positioned(
                  left: left ? 16 : null,
                  right: left ? null : 16,
                  top: widget.height * 0.24,
                  child: AnimatedOpacity(
                    opacity: _over ? 1 : 0,
                    duration: motion(context, W0.focus),
                    child: IconButton.filledTonal(
                      style: IconButton.styleFrom(backgroundColor: const Color(0x8C000000)),
                      onPressed: () => _step(step),
                      icon: Icon(left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: const Color(0xFFFFFFFF)),
                    ),
                  ),
                ),
            if (items.length > 1)
              Positioned(
                right: widget.side - 4,
                bottom: 40,
                child: Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      _Dot(key: ValueKey('hero dot $i'), on: i == _at % items.length, name: 'Show ${items[i].name}', onTap: () => _go(i)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One title's mark under the banner, clicked to go to it (the owner, 2026-12-26). The room that takes the click is
/// much larger than the mark, and it brightens under the pointer.
class _Dot extends StatefulWidget {
  const _Dot({super.key, required this.on, required this.name, required this.onTap});
  final bool on;
  final String name;
  final VoidCallback onTap;
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.on,
    label: widget.name,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: AnimatedContainer(
            duration: motion(context, W0.enter),
            curve: W0.curve,
            width: widget.on ? 30 : 8,
            height: 8,
            decoration: BoxDecoration(color: widget.on || _over ? W0.text : const Color(0x8CFFFFFF), borderRadius: BorderRadius.circular(4)),
          ),
        ),
      ),
    ),
  );
}

/// The banner's words, with the running time and age rating once the title's details come.
class _Words extends StatefulWidget {
  const _Words(this.m, {required this.onOpen});
  final MetaPreview m;
  final ValueChanged<MetaPreview> onOpen;
  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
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
  Widget build(BuildContext context) => WatchHeroText(widget.m, onOpen: widget.onOpen, facts: WatchHeroFacts(widget.m, full: _full));
}

/// Two short lines under the logo: what it is, its genre, how long and the year; then its age rating and score.
class WatchHeroFacts extends StatelessWidget {
  const WatchHeroFacts(this.m, {super.key, this.full});
  final MetaPreview m;
  final Meta? full;

  @override
  Widget build(BuildContext context) {
    final full = this.full;
    final seasons = full == null ? 0 : full.seasons.where((s) => s > 0).length;
    final length = m.type == 'movie' ? full?.runtime : (seasons > 0 ? '$seasons ${seasons == 1 ? 'season' : 'seasons'}' : null);
    final genres = m.genres.isNotEmpty ? m.genres : full?.genres ?? const <String>[];
    final line = [watchKind(m.type), ?genres.firstOrNull, ?length, ?(m.releaseInfo ?? full?.releaseInfo)].where((p) => p.isNotEmpty).join('  •  ');
    final age = full?.certification, score = m.imdbRating ?? full?.imdbRating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (line.isNotEmpty) Text(line, style: wt(15, w: FontWeight.w700)),
        // its room kept while the details come, so the words above don't jump
        const SizedBox(height: 8),
        SizedBox(
          height: 24,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (age != null)
                Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xB3FFFFFF)),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(age, style: wt(13, w: FontWeight.w700)),
                ),
              if (score != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: W0.rating, borderRadius: BorderRadius.circular(4)),
                  child: Text(
                    'IMDb',
                    style: wt(12, w: FontWeight.w800, c: const Color(0xFF111111)),
                  ),
                ),
                const SizedBox(width: 7),
                Text(score, style: wt(15, w: FontWeight.w700, c: W0.rating)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

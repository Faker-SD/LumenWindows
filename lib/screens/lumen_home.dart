import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/addons/stremio.dart';
import '../core/addons/watch_rows.dart';
import '../core/data/sports_data.dart';
import '../core/data/watch_library_data.dart';
import '../core/data/watch_progress_data.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/shelf.dart';
import 'sports.dart';
import 'watch/watch_continue.dart';
import 'watch/watch_go.dart' show watchOpenTitle, watchPlay;
import 'watch/watch_home_rows.dart' show WatchPoster;

// Home as Lumen's own on the phone (the owner's ask, 2026-12-02): what's popular
// large and turning by itself, Continue watching, My list, today's games, then
// the top ten movies and series. Vesper's Home stays in the code, unused here.

/// Lumen's colours, as the phone's: a near-black ground and its blue.
const lumenBlue = Color(0xFF2F8CFF);
const _ground = Color(0xFF0B0B0D);

class LumenHome extends StatefulWidget {
  const LumenHome({super.key});
  @override
  State<LumenHome> createState() => _LumenHomeState();
}

class _LumenHomeState extends State<LumenHome> {
  List<MetaPreview> _movies = const [], _series = const [];
  bool _asked = false;

  void _rows() {
    if (_asked) return;
    _asked = true;
    context.storeOnce.loadHomeRows((rows) {
      if (!mounted) return;
      List<MetaPreview> first(String type) {
        for (final r in rows) {
          if (r.catalog.type == type && r.items.isNotEmpty) return r.items;
        }
        return const [];
      }

      final m = first('movie'), s = first('series');
      if (m.length != _movies.length || s.length != _series.length) {
        setState(() {
          _movies = m;
          _series = s;
        });
      }
    });
  }

  static Widget _heading(String s, {VoidCallback? more}) => Padding(
    padding: const EdgeInsets.fromLTRB(Shelf.gutter, 26, Shelf.gutter, 12),
    child: GestureDetector(
      onTap: more,
      child: MouseRegion(
        cursor: more == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: Row(
          children: [
            Text(s, style: ts(21, w: FontWeight.w800)),
            if (more != null) const Icon(Icons.chevron_right_rounded, size: 26, color: Ink0.text),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    _rows();
    final s = context.store;
    final going = s.continueWatching();
    final saved = s.watchLibrary();
    final games = s.sportsShelf(limit: 20);
    final slides = <MetaPreview>[
      for (var k = 0; k < 6; k++) ...[
        if (k < _movies.length) _movies[k],
        if (k < _series.length) _series[k],
      ],
    ];
    return ColoredBox(
      color: _ground,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          _Carousel(slides),
          if (going.isNotEmpty && s.continueShown)
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: WatchContinueRow(items: going, side: Shelf.gutter),
            ),
          if (saved.isNotEmpty)
            Shelf(
              'My list',
              count: saved.length,
              itemWidth: 150,
              height: 225 + 48,
              item: (c, i) => WatchPoster(saved[i], size: const Size(150, 225), named: true, onTap: () => watchOpenTitle(c, saved[i].type, saved[i].id)),
            ),
          if (games.isNotEmpty) ...[
            _heading(games.any((g) => g['state'] == 'in') ? 'Live now' : 'Today\'s games', more: () => context.go('/sports')),
            SizedBox(
              height: GameCard.height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter),
                itemCount: games.length,
                separatorBuilder: (_, _) => const SizedBox(width: Shelf.gap),
                itemBuilder: (_, i) => SizedBox(width: 340, child: GameCard(games[i])),
              ),
            ),
          ],
          if (_movies.isNotEmpty) _TopTen('Top 10 movies', _movies),
          if (_series.isNotEmpty) _TopTen('Top 10 series', _series),
        ],
      ),
    );
  }
}

/// Popular movies and series in turn, large, moving on every seven seconds; the arrows and the dots move it too.
class _Carousel extends StatefulWidget {
  const _Carousel(this.items);
  final List<MetaPreview> items;
  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _page = PageController();
  int _at = 0;
  Timer? _turn;

  @override
  void initState() {
    super.initState();
    _turn = Timer.periodic(const Duration(seconds: 7), (_) => _go(_at + 1));
  }

  void _go(int to) {
    final n = widget.items.length;
    if (n < 2 || !_page.hasClients) return;
    _page.animateToPage(to % n < 0 ? to % n + n : to % n, duration: const Duration(milliseconds: 600), curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _turn?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.sizeOf(context).height * 0.62).clamp(380.0, 760.0);
    final items = widget.items;
    if (items.isEmpty) {
      return SizedBox(height: h, child: const Center(child: CircularProgressIndicator(color: lumenBlue)));
    }
    return SizedBox(
      height: h,
      child: Stack(
        children: [
          PageView.builder(
            controller: _page,
            itemCount: items.length,
            onPageChanged: (i) => setState(() => _at = i),
            itemBuilder: (c, i) => _Slide(items[i]),
          ),
          for (final (left, step) in [(true, -1), (false, 1)])
            Positioned(
              left: left ? 16 : null,
              right: left ? null : 16,
              top: 0,
              bottom: 0,
              child: Center(
                child: IconButton.filledTonal(
                  style: IconButton.styleFrom(backgroundColor: Colors.black38),
                  onPressed: () {
                    _turn?.cancel();
                    _go(_at + step);
                  },
                  icon: Icon(left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: Colors.white),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < items.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _at ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(color: i == _at ? Colors.white : Colors.white38, borderRadius: BorderRadius.circular(4)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String? _backdrop(MetaPreview t) {
  final b = t.background;
  if (b != null && b.startsWith('http')) return b;
  if (RegExp(r'^tt\d+$').hasMatch(t.id)) return 'https://images.metahub.space/background/large/${t.id}/img';
  return t.poster;
}

class _Slide extends StatelessWidget {
  const _Slide(this.t);
  final MetaPreview t;

  Widget _name() => Text(t.name, textAlign: TextAlign.center, maxLines: 2, style: ts(40, w: FontWeight.w900));

  @override
  Widget build(BuildContext context) {
    final pic = _backdrop(t);
    final facts = [t.releaseInfo ?? '', ...t.genres.take(2)].where((x) => x.isNotEmpty).join('  ·  ');
    return Stack(
      fit: StackFit.expand,
      children: [
        if (pic != null) Image.network(pic, fit: BoxFit.cover, filterQuality: FilterQuality.high, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1C2030))),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [_ground, Color(0xCC0B0B0D), Color(0x000B0B0D)], stops: [0, 0.35, 0.75]),
          ),
        ),
        Positioned(
          left: 80,
          right: 80,
          bottom: 36,
          child: Column(
            children: [
              if ((t.logo ?? '').startsWith('http'))
                Image.network(t.logo!, height: 96, errorBuilder: (_, _, _) => _name())
              else
                _name(),
              const SizedBox(height: 10),
              if (facts.isNotEmpty) Text(facts, textAlign: TextAlign.center, style: ts(15, c: Colors.white70)),
              if ((t.imdbRating ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFF5C518), borderRadius: BorderRadius.circular(5)),
                  child: Text('IMDb ${t.imdbRating}', style: ts(13, w: FontWeight.w800, c: Colors.black)),
                ),
              ],
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(t.description ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(15, c: Colors.white70)),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
                    onPressed: () => t.type == 'movie' ? watchPlay(context, t.type, t.id) : watchOpenTitle(context, t.type, t.id),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text('Play', style: ts(16, w: FontWeight.w800, c: Colors.black)),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16)),
                    onPressed: () => watchOpenTitle(context, t.type, t.id),
                    icon: const Icon(Icons.info_outline_rounded),
                    label: Text('More info', style: ts(16, w: FontWeight.w700)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The first ten, each with its place large beside it, as the phone's.
class _TopTen extends StatelessWidget {
  const _TopTen(this.title, this.items);
  final String title;
  final List<MetaPreview> items;
  @override
  Widget build(BuildContext context) {
    final l = items.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LumenHomeState._heading(title),
        SizedBox(
          height: 230,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter - 8),
            itemCount: l.length,
            itemBuilder: (c, k) => SizedBox(
              width: 200,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    bottom: -16,
                    child: Text(
                      '${k + 1}',
                      style: TextStyle(
                        fontSize: 140,
                        fontWeight: FontWeight.w900,
                        height: 1,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 3
                          ..color = Colors.white54,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    top: 0,
                    child: WatchPoster(l[k], size: const Size(136, 204), onTap: () => watchOpenTitle(c, l[k].type, l[k].id)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

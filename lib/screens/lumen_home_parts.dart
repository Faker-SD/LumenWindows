import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../core/addons/stremio.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart' show Row0;
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'game_card.dart' show openGame;
import 'sports_fold.dart' show leagueBadge;
import 'sports_row_card.dart' show rowLook, rowLookCard;
import 'watch/watch_go.dart' show watchOpenTitle, watchPlay;

// Home on a PC as on the phone (the owner, 2026-12-08): a smaller spotlight turning game, film, game, film; and
// today's games as the phone's cards, both crests, the score and the minute, or the time.

const _orange = Color(0xFFFF6A3D);
const _red = Color(0xFFE5304A);
const _tile = Color(0xFF15161C);

String _backdrop(MetaPreview t) {
  final b = t.background;
  if (b != null && b.startsWith('http')) return b;
  if (RegExp(r'^tt\d+$').hasMatch(t.id)) return 'https://images.metahub.space/background/large/${t.id}/img';
  return t.poster ?? '';
}

/// A row that the mouse can drag sideways too, as a finger would (the owner, 2026-12-08).
Widget dragRow(Widget list) => Builder(
  builder: (context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {...PointerDeviceKind.values}),
    child: list,
  ),
);

/// A competition's badge large; its name when it has none.
Widget leagueMarkOrName(String league, {double size = 30, double text = 14}) =>
    leagueBadge(league, size: size) ?? Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(text, w: FontWeight.w800, c: Ink0.dim));

/// What's on, the minute or the time: "62'", "HT", "7:30 PM", "Final".
String _when(Row0 g) => switch (g['state']) {
  'in' => '${g['clock'] ?? 'Live'}',
  'post' => '${g['clock'] ?? 'Final'}',
  _ => g['start_at'] is int ? clock(g['start_at'] as int) : '',
};

/// The spotlight: a game, a film, a game, a film, one at a time; it moves on every 7 s, the arrows and the dots
/// move it too.
class LumenSpot extends StatefulWidget {
  const LumenSpot({super.key, required this.films, required this.games});
  final List<MetaPreview> films;
  final List<Row0> games;
  @override
  State<LumenSpot> createState() => _LumenSpotState();
}

class _LumenSpotState extends State<LumenSpot> {
  final _page = PageController();
  int _at = 0;
  Timer? _turn;

  @override
  void initState() {
    super.initState();
    _turn = Timer.periodic(const Duration(seconds: 7), (_) => _go(_at + 1));
  }

  @override
  void dispose() {
    _turn?.cancel();
    _page.dispose();
    super.dispose();
  }

  List<Widget> get _slides {
    // the games that matter now: live first, then the next to start
    final live = widget.games.where((g) => g['state'] == 'in').toList();
    final soon = widget.games.where((g) => g['state'] == 'pre').toList();
    final gs = [...live, ...soon].where((g) => g['home'] != null && g['away'] != null).take(5).toList();
    final fs = widget.films.where((t) => _backdrop(t).isNotEmpty).take(5).toList();
    return [
      for (var k = 0; k < (gs.length > fs.length ? gs.length : fs.length); k++) ...[
        if (k < gs.length) _GameSlide(gs[k]),
        if (k < fs.length) _FilmSlide(fs[k]),
      ],
    ];
  }

  void _go(int to) {
    final n = _slides.length;
    if (n < 2 || !_page.hasClients) return;
    final next = ((to % n) + n) % n;
    if (next == 0 && _at == n - 1) {
      _page.jumpToPage(0);
    } else {
      _page.animateToPage(next, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    final top = MediaQuery.paddingOf(context).top;
    if (slides.isEmpty) return SizedBox(height: 400 + top, child: const Center(child: CircularProgressIndicator(color: _orange)));
    if (_at >= slides.length) _at = 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(28, 24 + top, 28, 0),
      child: Column(
        children: [
          SizedBox(
            height: 390, // a quarter larger (the owner, 2026-12-08)
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Stack(
                children: [
                  PageView(controller: _page, onPageChanged: (i) => setState(() => _at = i), children: slides),
                  for (final (left, step) in [(true, -1), (false, 1)])
                    Positioned(
                      left: left ? 10 : null,
                      right: left ? null : 10,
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
                ],
              ),
            ),
          ),
          if (slides.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < slides.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _at ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(color: i == _at ? _orange : Colors.white24, borderRadius: BorderRadius.circular(4)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Widget _pill(List<InlineSpan> t, Color edge) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
  decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(16), border: Border.all(color: edge.withValues(alpha: 0.85))),
  child: Text.rich(TextSpan(children: t), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w800).copyWith(letterSpacing: 0.4)),
);

Widget _key(IconData i, String t, VoidCallback tap, {bool main = false}) => main
    ? FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
        onPressed: tap,
        icon: Icon(i),
        label: Text(t, style: ts(15, w: FontWeight.w800)),
      )
    : OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
        onPressed: tap,
        icon: Icon(i),
        label: Text(t, style: ts(15, w: FontWeight.w700)),
      );

/// A game, as the owner's banner (2026-12-08): dark, each side's colour glowing from its edge with its crest large
/// there like a flag, the competition and LIVE at the top, both crests either side of a large score with the minute
/// under it in orange, where it's on, Watch now.
class _GameSlide extends StatelessWidget {
  const _GameSlide(this.g);
  final Row0 g;
  @override
  Widget build(BuildContext context) {
    final (a, b) = sidesInOrder(g);
    String n(String side) => '${g[side] ?? ''}';
    final live = g['state'] == 'in';
    final scores = g['state'] != 'pre' && !context.store.hideScores && g['${a}_score'] != null;
    Widget crest(String side, double size) => TeamCrest(g['${side}_logo'] as String?, n(side), short: g['${side}_short'] as String?, size: size);
    final ca = teamColor(g['${a}_color'] as String?, n(a)), cb = teamColor(g['${b}_color'] as String?, n(b));
    final league = '${g['league'] ?? g['event'] ?? ''}';
    final on = '${g['networks'] ?? ''}';
    void open() => openGame(context, g['id'] as String);
    Widget side(String s) => SizedBox(
      width: 260,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        crest(s, 104),
        const SizedBox(height: 12),
        Text(n(s), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(24, w: FontWeight.w800)),
      ]),
    );
    return GestureDetector(
      onTap: open,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF0C0E14)),
          // each side's colour from its own edge, and a pitch's green along the foot
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [ca.withValues(alpha: 0.75), ca.withValues(alpha: 0.12), cb.withValues(alpha: 0.12), cb.withValues(alpha: 0.75)], stops: const [0, 0.32, 0.68, 1]),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x55207A3A), Color(0x00207A3A)], stops: [0, 0.45]),
            ),
          ),
          // the crests large at the edges, like flags
          Positioned(left: -70, top: 40, bottom: 40, child: Opacity(opacity: 0.5, child: crest(a, 300))),
          Positioned(right: -70, top: 40, bottom: 40, child: Opacity(opacity: 0.5, child: crest(b, 300))),
          // the middle kept dark so the words read
          const DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(radius: 0.75, colors: [Color(0xE60C0E14), Color(0x000C0E14)])),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 22, 40, 22),
            child: Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white24)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  leagueBadge(league, size: 40) ?? Text(league.toUpperCase(), style: ts(15, w: FontWeight.w800).copyWith(letterSpacing: 0.5)),
                  if (live) ...[const SizedBox(width: 10), Text('●  LIVE', style: ts(15, w: FontWeight.w800, c: _red))],
                ]),
              ),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                side(a),
                SizedBox(
                  width: 300,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(scores ? '${g['${a}_score']} — ${g['${b}_score']}' : 'VS',
                        style: ts(scores ? 72 : 52, w: FontWeight.w900).copyWith(height: 1.0, letterSpacing: -1)),
                    const SizedBox(height: 8),
                    Text(_when(g), style: ts(20, w: FontWeight.w800, c: _orange)),
                  ]),
                ),
                side(b),
              ]),
              const Spacer(),
              if (on.isNotEmpty) ...[
                Text(live ? '$on  |  Live now' : on, style: ts(15, c: Colors.white70)),
                const SizedBox(height: 12),
              ],
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _key(Icons.play_arrow_rounded, live ? 'Watch now' : 'Open the game', open, main: true),
                const SizedBox(width: 14),
                _key(Icons.bar_chart_rounded, 'Details', open),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A film's slide (the owner, 2026-12-08): its picture large across the right as before; the words kept to the
/// dark third at the left, the lines wrapping one under another rather than running across the picture.
Widget _filmFrame({required String pic, required List<Widget> words}) => LayoutBuilder(
  builder: (context, c) => Stack(fit: StackFit.expand, children: [
    const ColoredBox(color: Color(0xFF0A0B0F)),
    Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      width: c.maxWidth * 0.72,
      child: Image.network(pic, fit: BoxFit.cover, alignment: const Alignment(0, -0.4), filterQuality: FilterQuality.high, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1C2030))),
    ),
    const DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0A0B0F), Color(0xF00A0B0F), Color(0x000A0B0F)], stops: [0, 0.3, 0.55])),
    ),
    Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: (c.maxWidth * 0.3).clamp(380.0, 640.0) + 48,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(48, 20, 0, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: words),
      ),
    ),
  ]),
);

class _FilmSlide extends StatelessWidget {
  const _FilmSlide(this.t);
  final MetaPreview t;
  @override
  Widget build(BuildContext context) {
    final facts = [...t.genres.take(2)].where((x) => x.isNotEmpty).join('  •  ');
    return GestureDetector(
      onTap: () => watchOpenTitle(context, t.type, t.id),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: _filmFrame(
          pic: _backdrop(t),
          words: [
            _pill([
              TextSpan(text: t.type == 'series' ? 'SERIES' : 'MOVIE', style: const TextStyle(color: _orange)),
              if ((t.releaseInfo ?? '').isNotEmpty) TextSpan(text: '  •  ${t.releaseInfo}'),
            ], _orange),
            const SizedBox(height: 14),
            if ((t.logo ?? '').startsWith('http'))
              Image.network(t.logo!, height: 60, fit: BoxFit.contain, alignment: Alignment.centerLeft, errorBuilder: (_, _, _) => Text(t.name, maxLines: 1, style: ts(32, w: FontWeight.w800)))
            else
              Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(32, w: FontWeight.w800)),
            const SizedBox(height: 10),
            Row(children: [
              if ((t.imdbRating ?? '').isNotEmpty) ...[
                const Icon(Icons.star_rounded, size: 20, color: Color(0xFFFFC53D)),
                const SizedBox(width: 4),
                Text(t.imdbRating!, style: ts(16, w: FontWeight.w800)),
                const SizedBox(width: 12),
              ],
              Flexible(child: Text(facts, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, c: Colors.white70))),
            ]),
            if ((t.description ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(t.description!, maxLines: 4, overflow: TextOverflow.ellipsis, style: ts(14, c: Colors.white60)),
            ],
            const SizedBox(height: 18),
            Row(children: [
              _key(Icons.play_arrow_rounded, 'Play', () => t.type == 'movie' ? watchPlay(context, t.type, t.id) : watchOpenTitle(context, t.type, t.id), main: true),
              const SizedBox(width: 12),
              _key(Icons.info_outline_rounded, 'More info', () => watchOpenTitle(context, t.type, t.id)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// A game of the day, as the phone's card: the competition's badge and name and LIVE, both crests either side of
/// the score and the minute (or the time), Watch.
class LumenGameCard extends StatelessWidget {
  const LumenGameCard(this.g, {super.key});
  final Row0 g;
  // a little bigger (the owner, 2026-12-21)
  static const height = 212.0;

  /// The row's height: lower with the board's dark cards, so they sit in it without room over and under them
  /// (the owner, 2026-12-08).
  static double heightOf(BuildContext context) => rowLook(context) ? 140.0 : height;
  static const width = 384.0;

  @override
  Widget build(BuildContext context) {
    if (g['home'] == null || g['away'] == null) return _event(context);
    final row = rowLookCard(context, g, scale: 0.89, hide: context.store.hideScores, tap: true);
    if (row != null) return row;
    final (a, b) = sidesInOrder(g);
    String n(String side) => '${g[side] ?? ''}';
    final live = g['state'] == 'in';
    final scores = g['state'] != 'pre' && !context.store.hideScores && g['${a}_score'] != null;
    final league = '${g['league'] ?? ''}';
    Widget side(String s) => SizedBox(
      width: 112,
      child: Column(children: [
        TeamCrest(g['${s}_logo'] as String?, n(s), short: g['${s}_short'] as String?, size: 54),
        const SizedBox(height: 7),
        Text(n(s), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(15, w: FontWeight.w700)),
      ]),
    );
    return _shell(
      context,
      league,
      live,
      Row(children: [
        side(a),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(scores ? '${g['${a}_score']} — ${g['${b}_score']}' : (g['state'] == 'pre' ? _when(g) : 'vs'), maxLines: 1, style: ts(scores ? 31 : 23, w: FontWeight.w800)),
            if (scores || g['state'] != 'pre') Text(_when(g), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w700, c: live ? _orange : Ink0.dim)),
          ]),
        ),
        side(b),
      ]),
    );
  }

  Widget _event(BuildContext context) => _shell(
    context,
    '${g['league'] ?? ''}',
    g['state'] == 'in',
    Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${g['event'] ?? g['league'] ?? ''}', maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(_when(g), style: ts(13, w: FontWeight.w700, c: g['state'] == 'in' ? _orange : Ink0.dim)),
    ]),
  );

  Widget _shell(BuildContext context, String league, bool live, Widget middle) => Material(
    color: _tile,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0x1FFFFFFF))),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => openGame(context, g['id'] as String),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(children: [
          SizedBox(
            height: 38,
            child: Stack(children: [
              Center(child: leagueMarkOrName(league, size: 38, text: 13.5)),
              if (live)
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(6)),
                    child: Text('● LIVE', style: ts(11, w: FontWeight.w800)),
                  ),
                ),
            ]),
          ),
          Expanded(child: Center(child: middle)),
          Container(height: 1, color: const Color(0x14FFFFFF)),
          const SizedBox(height: 7),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.play_arrow_rounded, size: 18, color: _orange),
            const SizedBox(width: 4),
            Text(live ? 'Watch live' : 'Open', style: ts(13.5, w: FontWeight.w800, c: _orange)),
          ]),
        ]),
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';


import '../core/data/home_data.dart';
import '../core/data/sports_data.dart';
import '../core/data/title_data.dart';
import '../core/data/version_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import '../ui/tv.dart';
import 'player.dart';
import 'popout.dart';
import 'sports.dart';

const _dwell = Duration(seconds: 9);
const _fade = Duration(milliseconds: 520);
const _previewFrom = Duration(minutes: 5);

void openTitle(BuildContext context, String id) => goOrPush(context, '/title/${Uri.encodeComponent(id)}');

/// The large rotating banner. It pauses while hovered or focused, and it stops
/// any preview once the page is covered or scrolled well away.
class Spotlight extends StatefulWidget {
  const Spotlight(this.slides, {super.key, this.start, this.onShow});
  final List<Slide> slides;
  final String? start;
  final ValueChanged<String>? onShow;
  @override
  State<Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<Spotlight> {
  late String? _at = widget.start;
  Timer? _timer;
  Engine? _engine;
  String? _problem;
  bool _hover = false;
  bool _focus = false;
  bool _awake = true;
  bool _still = false;
  bool _starting = false;

  int get _index {
    final i = widget.slides.indexWhere((s) => s.key == _at);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turns false when a page such as the player covers Home.
    final awake = TickerMode.valuesOf(context).enabled;
    _still = MediaQuery.disableAnimationsOf(context);
    if (awake != _awake) {
      _awake = awake;
      if (!awake) _dropPreview();
    }
    if (awake && widget.slides.length > 1) _warm(widget.slides[(_index + 1) % widget.slides.length]);
  }

  @override
  void didUpdateWidget(Spotlight old) {
    super.didUpdateWidget(old);
    // The programme ended and its slide went, so its preview goes too.
    if (_engine != null && !widget.slides.any((s) => s.key == _at)) _dropPreview();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(_dwell, (_) {
      if (_awake && !_hover && !_focus && _engine == null && !_starting && !_still) _step(1);
    });
  }

  void _warm(Slide s) {
    final u = s.kind == 'movie' || s.kind == 'series' ? artUrl(s.row['logo'] as String?) : null;
    if (u != null) precacheImage(ResizeImage(NetworkImage(u), width: posterCache), context, onError: (_, _) {});
  }

  void _show(int index) {
    final list = widget.slides;
    if (list.isEmpty) return;
    final next = list[index % list.length];
    setState(() {
      _dropPreview();
      _problem = null;
      _at = next.key;
    });
    widget.onShow?.call(next.key);
    _warm(list[(index + 1) % list.length]);
  }

  void _step(int by) => _show(_index + by);

  void _press(int by) {
    _step(by);
    _arm();
  }

  // The connection closes at once, so the player can open right after. The
  // engine itself outlives the fade, because the old slide still draws it.
  void _dropPreview() {
    final e = _engine;
    if (e == null) return;
    _engine = null;
    e.current = null;
    e.player.stop();
    Future<void>.delayed(_fade + const Duration(milliseconds: 120), e.dispose);
  }

  Future<void> _togglePreview(Slide s) async {
    if (_engine != null) return setState(_dropPreview);
    if (_starting || popOut.busy) return;
    final store = context.storeOnce;
    setState(() {
      _problem = null;
      _at = s.key;
    });
    _starting = true;
    final pl = await store.previewOf(s);
    _starting = false;
    if (!mounted || !_awake || _at != s.key) return;
    if (pl == null) return setState(() => _problem = 'Preview is not available for this one.');
    final e = previewEngine(context.storeOnce);
    setState(() => _engine = e);
    await e.play(pl, from: s.kind == 'movie' ? _previewFrom : null);
  }

  Future<void> _choose(BuildContext k) async {
    final s = context.storeOnce;
    final box = k.findRenderObject() as RenderBox?;
    final at = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height));
    await showMenu<void>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        for (final e in spotlightKinds.entries)
          PopupMenuItem<void>(
            onTap: () => s.setSpotlightShows(e.key, s.spotlightOff.contains(e.key)),
            child: Row(children: [Icon(s.spotlightOff.contains(e.key) ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18), const SizedBox(width: 10), Text(e.value)]),
          ),
      ],
    );
  }

  void _leave(VoidCallback go) {
    setState(_dropPreview);
    go();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dropPreview();
    super.dispose();
  }

  Widget _dots() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < widget.slides.length; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _show(i);
            _arm();
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: i == _index ? 24 : 7,
                height: 7,
                decoration: ShapeDecoration(color: i == _index ? context.accent : Ink0.text.withValues(alpha: 0.32), shape: squircle(4)),
              ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final list = widget.slides;
    final slide = list[_index];
    final e = _engine;
    final many = list.length > 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Shelf.gutter, 0, Shelf.gutter, 6),
      child: LayoutBuilder(
        builder: (_, box) => Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (v) => _focus = v,
          child: MouseRegion(
            onEnter: (_) => _hover = true,
            onExit: (_) => _hover = false,
            child: Container(
              // a fifth bigger (the owner, 2026-12-21)
              height: (box.maxWidth * 0.41).clamp(446.0, 564.0),
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(24)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: _fade,
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (c, prev) => Stack(fit: StackFit.expand, children: [...prev, ?c]),
                    child: _SlideView(
                      slide,
                      key: ValueKey(slide.key),
                      width: box.maxWidth,
                      video: e == null ? null : ExcludeFocus(child: e.player.view(key: ValueKey(e), fit: BoxFit.cover)),
                      engine: e,
                      problem: _problem,
                      onPreview: () => _togglePreview(slide),
                      onLeave: _leave,
                    ),
                  ),
                  // What shows here: live games, channels on now, recent movies and series.
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Builder(
                      builder: (k) => GlassKey(Icons.tune_rounded, tip: 'Choose what shows here', onTap: () => _choose(k)),
                    ),
                  ),
                  if (many) ...[
                    Positioned(left: 14, top: 0, bottom: 0, child: Center(child: GlassKey(Icons.chevron_left_rounded, tip: 'Previous', onTap: () => _press(-1)))),
                    Positioned(right: 14, top: 0, bottom: 0, child: Center(child: GlassKey(Icons.chevron_right_rounded, tip: 'Next', onTap: () => _press(1)))),
                    Positioned(left: 0, right: 0, bottom: 8, child: Center(child: _dots())),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView(this.s, {super.key, required this.width, required this.video, required this.engine, required this.problem, required this.onPreview, required this.onLeave});
  final Slide s;
  final double width;
  final Widget? video;
  final Engine? engine;
  final String? problem;
  final VoidCallback onPreview;
  final void Function(VoidCallback) onLeave;

  Row0 get r => s.row;
  String? get _art => r['logo'] as String?;

  Widget _backdrop(BuildContext context) {
    // A game: both teams' colours on a slant, the crests large and high, as a sports app's live card.
    if (s.kind == 'game') {
      String n(String side) => '${r[side] ?? ''}';
      // the two teams' colours flowing into each other on dark, their crests large and faint at the edges, as
      // the phone's game card (the owner, 2026-12-21: the slant looked plain)
      final a = teamColor(r['away_color'] as String?, n('away')), h = teamColor(r['home_color'] as String?, n('home'));
      Color deep(Color c, double k) => Color.lerp(c, const Color(0xFF05060A), k)!;
      Widget faint(String side) => Opacity(opacity: 0.13, child: TeamCrest(r['${side}_logo'] as String?, n(side), short: r['${side}_short'] as String?, size: 380));
      return Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [deep(a, 0.25), deep(a, 0.7), deep(h, 0.7), deep(h, 0.25)],
                stops: const [0, 0.42, 0.58, 1],
              ),
            ),
          ),
          Positioned(left: -70, top: -40, bottom: -40, child: Center(child: faint('away'))),
          Positioned(right: -70, top: -40, bottom: -40, child: Center(child: faint('home'))),
        ],
      );
    }
    final wash = s.kind == 'game' ? CrestWash(r['away_logo'] as String?, r['home_logo'] as String?) : Wash(_art, cache: s.kind == 'channel' ? logoCache : posterCache, sigma: 34, opacity: s.kind == 'channel' ? 0.5 : 0.72);
    // Only what a title page already fetched. Home itself never asks TMDB.
    final wide = s.kind == 'movie' || s.kind == 'series' ? context.storeOnce.backdropOf(r['id'] as String) : null;
    return ColoredBox(
      color: tintOf(context.accent, '${r['title'] ?? r['id']}', lightness: 0.16),
      child: wide == null ? wash : Art(wide, cache: budget.backdropWidth, fallback: wash),
    );
  }

  // a crest in a soft round plate, so a dark crest still shows on its team's colour
  static Widget _ring(Widget crest) => Container(
    width: 140,
    height: 140,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.1), border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1.5)),
    child: crest,
  );

  Widget _feature(BuildContext context) => switch (s.kind) {
    'game' => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ring(TeamCrest(r['away_logo'] as String?, '${r['away']}', short: r['away_short'] as String?, size: 96)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: Text('VS', style: ts(20, w: FontWeight.w800, c: Ink0.dim))),
        _ring(TeamCrest(r['home_logo'] as String?, '${r['home']}', short: r['home_short'] as String?, size: 96)),
      ],
    ),
    'channel' => Center(
      child: SizedBox.square(
        dimension: 180,
        child: ClipRRect(borderRadius: BorderRadius.circular(28), child: LogoPlate(_art, '${r['title']}', logo: 116)),
      ),
    ),
    _ => AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: [BoxShadow(color: Ink0.bg.withValues(alpha: 0.7), blurRadius: 32, offset: const Offset(0, 14))],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Art(_art, cache: posterCache, fallback: TitleArt('${r['title']}'))),
      ),
    ),
  };

  (String, String, String?) _copy() {
    final now = nowS();
    switch (s.kind) {
      case 'game':
        return ('${r['league']}  ·  Live', gameTitle(r), [if (r['clock'] != null) '${r['clock']}', if ('${r['networks'] ?? ''}'.isNotEmpty) '${r['networks']}'].join('  ·  '));
      case 'channel':
        final end = r['now_end'] as int;
        return ('On now  ·  ${r['title']}', '${r['now_title']}', '${clock(r['now_start'] as int)} to ${clock(end)}  ·  ${left(end - now < 0 ? 0 : end - now)} left');
      default:
        final rating = r['rating'] as num?;
        final facts = [if (r['year'] != null) '${r['year']}', if (rating != null && rating != 0) '★ $rating'].join('  ·  ');
        return (s.kind == 'movie' ? 'Recently added' : 'Recently updated', '${r['title']}', facts.isEmpty ? null : facts);
    }
  }

  List<Widget> _actions(BuildContext context) {
    final id = r['id'] as String;
    final previews = s.kind == 'channel' || s.kind == 'movie';
    return [
      switch (s.kind) {
        'game' => Action0('Watch live', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: () => onLeave(() => openGame(context, id))),
        'channel' => Action0('Watch now', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: () => onLeave(() => playChannel(context, id))),
        'movie' => Action0('Play', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: () => onLeave(() => playMovie(context, context.storeOnce.openCopy(id)))),
        _ => Action0('View series', main: true, start: true, icon: Icons.video_library_rounded, onTap: () => onLeave(() => openTitle(context, id))),
      },
      if (s.kind == 'movie') ...[const SizedBox(width: 10), Action0('Details', onTap: () => onLeave(() => openTitle(context, id)))],
      if (previews) ...[
        const SizedBox(width: 10),
        Tooltip(
          message: 'Plays with no sound. Uses one connection from your provider.',
          child: Action0(engine == null ? 'Preview' : 'Stop preview', icon: engine == null ? Icons.volume_off_rounded : Icons.stop_rounded, onTap: onPreview),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final (kicker, title, facts) = _copy();
    final start = r['now_start'] as int?;
    final end = r['now_end'] as int?;
    final blurb = (s.kind == 'channel' ? r['now_blurb'] : r['plot']) as String?;
    final e = engine;
    return Stack(
      fit: StackFit.expand,
      children: [
        _backdrop(context),
        ?video,
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Ink0.bg.withValues(alpha: s.kind == 'game' ? 0.35 : (video == null ? 0.9 : 0.72)), Ink0.bg.withValues(alpha: s.kind == 'game' ? 0 : (video == null ? 0.42 : 0.08))],
              stops: const [0.28, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Ink0.bg.withValues(alpha: 0.55), Ink0.bg.withValues(alpha: 0)]),
          ),
        ),
        // The title comes first, so in a narrow window the artwork gives way.
        if (video == null && width - (width * 0.56).clamp(420.0, 680.0) - 144 >= 200) Positioned(right: 72, top: 30, bottom: 30, child: Center(child: _feature(context))),
        Positioned(
          left: 72,
          bottom: 34,
          width: (width * 0.56).clamp(420.0, 680.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (s.kind == 'game') ...[const LiveDot(), const SizedBox(width: 8)],
                  Expanded(child: Text(kicker, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500, c: Ink0.dim))),
                ],
              ),
              const SizedBox(height: 10),
              if (s.kind == 'game')
                // The teams one above the other, with the score beside each, big.
                for (final side in const ['away', 'home'])
                  Row(
                    children: [
                      Flexible(child: Text('${r[side] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(38, w: FontWeight.w800).copyWith(height: 1.1))),
                      if (r['state'] != 'pre' && !context.store.hideScores && r['${side}_score'] != null) ...[const SizedBox(width: 18), Text('${r['${side}_score']}', style: ts(38, w: FontWeight.w800).copyWith(height: 1.1))],
                    ],
                  )
              else
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(36, w: FontWeight.w700).copyWith(height: 1.15)),
              if (facts != null) ...[const SizedBox(height: 8), Text(facts, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim))],
              if (s.kind == 'channel' && start != null && end != null && end > start) ...[
                const SizedBox(height: 10),
                SizedBox(width: 320, child: Bar0((nowS() - start) / (end - start))),
              ],
              if (blurb != null && blurb.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim)),
              ],
              const SizedBox(height: 16),
              Row(children: _actions(context)),
              if (problem != null) ...[const SizedBox(height: 6), Text(problem!, style: ts(13, c: Ink0.faint))],
              if (e != null)
                ValueListenableBuilder(
                  valueListenable: e.status,
                  builder: (_, status, _) => status == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 6), child: Text(status, style: ts(13, c: Ink0.dim))),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/guide_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../ui/look.dart';
import 'channel_menu.dart';
import 'guide_tools.dart';

/// What the Style menu turns on and off. All on until the user says otherwise.
class GuideStyle {
  GuideStyle(Store s, {this.sources = 1}) : numbers = s.pref('guide.numbers') != '0', logos = s.pref('guide.logos') != '0', timeLeft = s.pref('guide.left') != '0', sports = s.pref('guide.sports') != '0', colorful = s.pref(guideTintPref) == 'color';
  final int sources;
  final bool colorful;
  final bool numbers;
  final bool logos;
  final bool timeLeft;
  final bool sports;
}

// Words a sports listing uses, drawn from the same list search uses.
final _sporty = RegExp('\\b(vs?|${[for (final s in sports) ...?sportWords[s]].map(RegExp.escape).join('|')})\\b', caseSensitive: false);

const _lineStyle = BoxDecoration(border: Border(bottom: BorderSide(color: Ink0.edge, width: 0.5)));

/// The day and the time to the second, which is how a live guide earns trust.
class GuideClock extends StatefulWidget {
  const GuideClock(this.day, {super.key});
  final int day;
  @override
  State<GuideClock> createState() => _GuideClockState();
}

class _GuideClockState extends State<GuideClock> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  String _time() {
    final t = DateTime.now();
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    String two(int n) => '$n'.padLeft(2, '0');
    return '$h:${two(t.minute)}:${two(t.second)} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(dayName(widget.day), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w500))),
      Text(_time(), style: ts(12.5, c: Ink0.dim)),
      const SizedBox(width: 10),
    ],
  );
}

class GuideNowPill extends StatelessWidget {
  const GuideNowPill(this.now, {super.key});
  final int now;
  static const width = 70.0;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 22,
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: Ink0.live, shape: const StadiumBorder(), shadows: [BoxShadow(color: Ink0.live.withValues(alpha: 0.55), blurRadius: 14)]),
    child: Text(clock(now), style: ts(12, w: FontWeight.w500, c: Colors.white)),
  );
}

class GuideNowLine extends StatelessWidget {
  const GuideNowLine({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 1.5,
    decoration: BoxDecoration(color: Ink0.live, boxShadow: [BoxShadow(color: Ink0.live.withValues(alpha: 0.6), blurRadius: 9)]),
  );
}

class GuideHours extends StatelessWidget {
  const GuideHours({super.key, required this.from, required this.to, required this.now, required this.x});
  final int from;
  final int to;
  final int now;
  final double Function(int) x;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      for (var t = from; t < to; t += 1800)
        // The time marker covers this spot, so the label steps aside for it.
        if ((x(t) + 30 - x(now)).abs() > 72) Positioned(left: x(t) + 4, top: 7, child: Text(clock(t), style: ts(12.5, c: Ink0.dim))),
    ],
  );
}

class GuideName extends StatelessWidget {
  const GuideName(this.c, {super.key, required this.look, required this.on, required this.onTap, required this.large});
  final Row0 c;
  final GuideStyle look;
  final bool on;
  final VoidCallback onTap;
  final bool large;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: _lineStyle,
    child: ChannelMenuArea(
      c: c,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Card0(
          onTap: onTap,
          radius: 9,
          color: on ? Ink0.raised : Colors.transparent,
          hoverColor: on ? Ink0.raised : Ink0.panel,
          pad: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              if (look.sources > 1) SourceBar(c),
              if (look.numbers) ...[ChannelNumber(c['number'] as int?, width: 38, right: true, size: 12.5), const SizedBox(width: 10)],
              if (look.logos) ...[Logo0(c['logo'] as String?, c['label'] as String, size: large ? 34 : 26), const SizedBox(width: 10)],
              Expanded(child: Text('${c['label']}', maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500))),
              CatchupMark(c),
              MoreButton(c: c),
            ],
          ),
        ),
      ),
    ),
  );
}

class GuideLane extends StatelessWidget {
  const GuideLane({super.key, required this.c, required this.shows, required this.look, required this.end, required this.x, required this.across, required this.picked, required this.onPick, required this.onWatch, required this.large});
  final Row0 c;
  final List<Row0> shows;
  final GuideStyle look;
  final int end;
  final double Function(int) x;
  final ScrollController across;
  final int? picked;
  final ValueChanged<int?> onPick;
  final ValueChanged<Row0> onWatch;
  final bool large;

  // Where the listings leave a hole, so it reads as empty and can be picked.
  List<(double, double)> _gaps(double right, double Function(Row0, String) at) {
    final out = <(double, double)>[];
    var from = 0.0;
    for (final p in shows) {
      final to = at(p, 'start_at');
      if (to - from >= _gapFrom) out.add((from, to));
      if (at(p, 'end_at') > from) from = at(p, 'end_at');
    }
    if (right - from >= _gapFrom) out.add((from, right));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (shows.isEmpty) return _EmptyLane(c: c, across: across, onPick: () => onPick(null));
    final now = nowS();
    final right = x(end);
    final days = (c['catchup_days'] as int?) ?? 0;
    double at(Row0 p, String k) => x(p[k] as int).clamp(0.0, right);
    return DecoratedBox(
      decoration: _lineStyle,
      child: ChannelMenuArea(
        c: c,
        child: Stack(
          children: [
            for (final (from, to) in _gaps(right, at))
              Positioned(left: from, width: to - from, top: 0, bottom: 0, child: _Gap(onTap: () => onPick(null))),
            for (final p in shows)
              Positioned(
                left: at(p, 'start_at'),
                width: (at(p, 'end_at') - at(p, 'start_at') - 2).clamp(0.0, right),
                top: 2,
                bottom: 2,
                child: _Cell(p: p, now: now, look: look, on: picked == p['start_at'], large: large, at: at(p, 'start_at'), wide: at(p, 'end_at') - at(p, 'start_at'), across: across, back: (p['end_at'] as int) <= now && catchUpOpen(days, p['start_at'] as int, now), onTap: () => onPick(p['start_at'] as int), onWatch: () => onWatch(p)),
              ),
          ],
        ),
      ),
    );
  }
}

// About a quarter of an hour, so a stray minute between programmes stays quiet.
const _gapFrom = 70.0;
const _gapLabelFrom = 170.0;

/// A hole in a channel's listings.
class _Gap extends StatelessWidget {
  const _Gap({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: LayoutBuilder(
      builder: (_, box) => Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(child: CustomPaint(painter: _Hatch())),
          if (box.maxWidth >= _gapLabelFrom) Padding(padding: const EdgeInsets.only(left: 10), child: Align(alignment: Alignment.centerLeft, child: Text('Nothing listed', maxLines: 1, style: ts(13, c: Ink0.faint)))),
        ],
      ),
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell({required this.p, required this.now, required this.look, required this.on, required this.large, required this.at, required this.wide, required this.across, required this.back, required this.onTap, required this.onWatch});
  final Row0 p;

  /// Over, and still kept by the provider, so it can play from its start.
  final bool back;
  final double at;
  final double wide;
  final ScrollController across;
  final int now;
  final GuideStyle look;
  final bool on;
  final bool large;
  final VoidCallback onTap;
  final VoidCallback onWatch;
  @override
  Widget build(BuildContext context) {
    final start = p['start_at'] as int;
    final end = p['end_at'] as int;
    final title = '${p['title']}';
    final current = start <= now && end > now;
    final past = end <= now;
    final done = current ? ((now - start) / (end - start)).clamp(0.0, 1.0) : 0.0;
    final fg = past ? Ink0.faint : Ink0.text;
    final accent = context.accent;
    final tint = look.colorful ? guideTints[p['kind']] : null;
    // A programme that began off to the left keeps its name in view.
    final body = AnimatedBuilder(
      animation: across,
      builder: (_, child) => Padding(padding: EdgeInsets.only(left: across.hasClients ? (across.offset - at).clamp(0.0, (wide - 110).clamp(0.0, wide)) : 0), child: child),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: on || current ? FontWeight.w500 : FontWeight.w400, c: fg)),
                if (large) Text(clock(start), maxLines: 1, overflow: TextOverflow.clip, style: ts(12, c: Ink0.dim)),
              ],
            ),
          ),
          // A programme cut off by the edge of the day can be too narrow for this.
          if (current && look.timeLeft && wide > 60) ...[const SizedBox(width: 8), Flexible(child: Text(left(end - now), maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: ts(12, c: Ink0.dim)))],
          if (back && wide > 90) ...[const SizedBox(width: 6), const Icon(Icons.replay_rounded, size: 14, color: Ink0.dim)],
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // On air, the block fills with color as the programme runs.
        if (current)
          Clip0(
            radius: 8,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: done,
                heightFactor: 1,
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [accent.withValues(alpha: 0.14), accent.withValues(alpha: 0.42)]))),
              ),
            ),
          ),
        // The glow goes behind the block, so it never washes over the text.
        if (on) IgnorePointer(child: DecoratedBox(decoration: ShapeDecoration(shape: squircle(8), shadows: [BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 16)]))),
        Card0(
          onTap: onTap,
          onDoubleTap: onWatch,
          instant: true,
          radius: 8,
          color: on ? accent.withValues(alpha: 0.4) : (tint?.withValues(alpha: past ? 0.14 : 0.3) ?? (current ? Ink0.panel : (past ? Colors.transparent : Ink0.panel))),
          hoverColor: on ? accent.withValues(alpha: 0.46) : (tint?.withValues(alpha: 0.42) ?? Ink0.raised),
          pad: const EdgeInsets.symmetric(horizontal: 10),
          child: body,
        ),
        if (look.sports && !past && _sporty.hasMatch(title))
          Positioned(left: 3, top: 9, bottom: 9, child: IgnorePointer(child: Container(width: 2.5, decoration: ShapeDecoration(color: accent, shape: const StadiumBorder())))),
        if (on)
          IgnorePointer(
            child: DecoratedBox(decoration: ShapeDecoration(shape: squircle(8, side: BorderSide(color: Ink0.text.withValues(alpha: 0.85), width: 1)))),
          ),
      ],
    );
  }
}

class _Hatch extends CustomPainter {
  const _Hatch();
  static const _gap = 15.0;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Ink0.text.withValues(alpha: 0.035)
      ..strokeWidth = 1;
    final path = Path();
    for (var x = -size.height; x < size.width; x += _gap) {
      path
        ..moveTo(x, size.height)
        ..lineTo(x + size.height, 0);
    }
    canvas.drawPath(path, line..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_Hatch old) => false;
}

/// A calm empty row. Its note travels with the scroll, so the fix is always in reach.
class _EmptyLane extends StatelessWidget {
  const _EmptyLane({required this.c, required this.across, required this.onPick});
  final Row0 c;
  final ScrollController across;
  final VoidCallback onPick;
  @override
  Widget build(BuildContext context) {
    final linked = c['has_guide'] == 1;
    return DecoratedBox(
      decoration: _lineStyle,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPick,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(child: CustomPaint(painter: _Hatch())),
            Align(
              alignment: Alignment.centerLeft,
              child: AnimatedBuilder(
                animation: across,
                builder: (_, child) => Transform.translate(offset: Offset(across.hasClients ? across.offset : 0, 0), child: child),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(linked ? 'Nothing listed this day' : 'No guide for this channel', style: ts(13, c: Ink0.faint)),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => fixMatch(context, c['id'] as String),
                        child: MouseRegion(cursor: SystemMouseCursors.click, child: Text('Fix match', style: ts(13, c: context.accent))),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The List view: one line per channel, what is on and what is next.
class GuideListRow extends StatelessWidget {
  const GuideListRow(this.c, {super.key, required this.look, required this.on, required this.onTap, required this.onWatch});
  final Row0 c;
  final GuideStyle look;
  final bool on;
  final VoidCallback onTap;
  final VoidCallback onWatch;
  @override
  Widget build(BuildContext context) {
    final start = c['now_start'] as int?;
    final end = c['now_end'] as int?;
    final nextAt = c['next_start'] as int?;
    final now = nowS();
    return DecoratedBox(
      decoration: _lineStyle,
      child: ChannelMenuArea(
        c: c,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Card0(
            onTap: onTap,
            onDoubleTap: onWatch,
            instant: true,
            radius: 9,
            color: on ? Ink0.raised : Colors.transparent,
            hoverColor: on ? Ink0.raised : Ink0.panel,
            pad: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                if (look.sources > 1) SourceBar(c),
                if (look.numbers) ...[ChannelNumber(c['number'] as int?, width: 38, right: true, size: 12.5), const SizedBox(width: 10)],
                if (look.logos) ...[Logo0(c['logo'] as String?, c['label'] as String, size: 30), const SizedBox(width: 10)],
                SizedBox(width: 190, child: Text('${c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text((c['now_title'] as String?) ?? 'No guide right now', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: c['now_title'] == null ? Ink0.faint : Ink0.text)),
                      if (start != null && end != null) ...[const SizedBox(height: 4), Bar0((now - start) / (end - start), height: 2, color: context.accent)],
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                if (look.timeLeft && end != null) ...[SizedBox(width: 74, child: Text(left(end - now), style: ts(12.5, c: Ink0.dim))), const SizedBox(width: 10)],
                Expanded(
                  flex: 2,
                  child: Text(c['next_title'] == null ? '' : '${nextAt == null ? '' : '${clock(nextAt)}  '}${c['next_title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
                ),
                MoreButton(c: c),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

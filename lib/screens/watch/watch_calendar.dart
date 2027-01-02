import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/brain/calendar.dart';
import '../../core/data/calendar_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_hero.dart' show watchArt;

const watchCalendarPath = '/watch/calendar';

/// Your calendar (the owner, 2027-01-01): the month with each day filled by its title's picture, the chosen day
/// beside it, or day by day. Lumen's own look.
class WatchCalendarPage extends StatefulWidget {
  const WatchCalendarPage({super.key, this.now});

  /// For tests: what today is.
  final DateTime? now;
  @override
  State<WatchCalendarPage> createState() => _WatchCalendarPageState();
}

class _WatchCalendarPageState extends State<WatchCalendarPage> {
  final _cal = WatchCalendar();
  late final DateTime today = dayOf(widget.now ?? DateTime.now());
  late DateTime month = DateTime(today.year, today.month);
  late DateTime day = today;
  bool agenda = false;
  bool _asked = false;
  // which way the month went, for how it slides in
  int way = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final store = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_cal.load(store));
    });
  }

  @override
  void dispose() {
    _cal.dispose();
    super.dispose();
  }

  void _month(int by) => setState(() {
    way = by;
    month = DateTime(month.year, month.month + by);
    // the day shown is one of the month's: today in its own month, else its first with something
    if (month.year == today.year && month.month == today.month) {
      day = today;
      return;
    }
    day = month;
    for (var d = month; d.month == month.month; d = DateTime(d.year, d.month, d.day + 1)) {
      if (_cal.days[d] != null) {
        day = d;
        break;
      }
    }
  });

  void _pick(DateTime d) => setState(() {
    if (d.month != month.month || d.year != month.year) {
      way = d.isAfter(month) ? 1 : -1;
      month = DateTime(d.year, d.month);
    }
    day = d;
  });

  Future<void> _open(Airing a) async {
    final store = context.storeOnce;
    await context.push('/watch/title/${Uri.encodeComponent(a.show.type)}/${Uri.encodeComponent(a.show.id)}');
    // it may have been saved, taken off or watched there
    if (mounted) unawaited(_cal.load(store));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _cal,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final side = W0.side(context);
        final wide = box.maxWidth >= 900;
        final empty = _cal.days.isEmpty;
        final Widget body;
        if (empty && !_cal.loading) {
          body = SingleChildScrollView(child: _nothing());
        } else if (agenda) {
          body = _agenda(side);
        } else if (wide) {
          body = Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: LayoutBuilder(
              builder: (context, in_) {
                final w = in_.maxWidth * 0.64;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: w, child: SingleChildScrollView(child: _grid(w, in_.maxHeight))),
                    const SizedBox(width: 36),
                    Expanded(child: SingleChildScrollView(padding: const EdgeInsets.only(bottom: 40), child: _dayList())),
                  ],
                );
              },
            ),
          );
        } else {
          body = ListView(
            padding: EdgeInsets.fromLTRB(side, 0, side, 40),
            children: [_grid(box.maxWidth - side * 2, null), const SizedBox(height: 20), _dayList()],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top - 8, side, 14),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 20,
                runSpacing: 10,
                children: [
                  Text('Calendar', style: wt(isTv ? 28 : 32, w: FontWeight.w800)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TvStart(child: WPill('Month', key: const ValueKey('calendar month'), on: !agenda, onTap: () => setState(() => agenda = false))),
                      const SizedBox(width: 8),
                      WPill('Agenda', key: const ValueKey('calendar agenda'), on: agenda, onTap: () => setState(() => agenda = true)),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 2,
              child: _cal.loading && _cal.total > 0
                  ? LinearProgressIndicator(value: 1 - _cal.left / _cal.total, minHeight: 2, color: context.accent, backgroundColor: Colors.transparent)
                  : null,
            ),
            const SizedBox(height: 8),
            Expanded(child: body),
          ],
        );
      },
    ),
  );

  Widget _nothing() => Padding(
    padding: const EdgeInsets.fromLTRB(32, 90, 32, 32),
    child: Column(
      children: [
        Icon(Icons.calendar_month_rounded, size: 56, color: context.accent),
        const SizedBox(height: 18),
        Text('Nothing on your calendar yet', textAlign: TextAlign.center, style: wt(22, w: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('Save a series to your Library, or start watching one, and its new episodes show here on the day they come out.', textAlign: TextAlign.center, style: wt(15, c: W0.text2, height: 1.4)),
      ],
    ),
  );

  Widget _grid(double width, double? tall) {
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final ds = monthDays(month.year, month.month, firstWeekday: first);
    const gap = 8.0;
    final w = (width - gap * 6) / 7;
    final most = w * (w > 90 ? 0.9 : 1.3);
    // the whole month is on the screen, its squares as low as that takes
    final h = tall == null ? most : ((tall - 92) / (ds.length / 7) - gap).clamp(58.0, most < 58 ? 58.0 : most);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: monthNames[month.month - 1],
                  children: [TextSpan(text: '  ${month.year}', style: wt(24, w: FontWeight.w500, c: W0.text3))],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: wt(24, w: FontWeight.w800),
              ),
            ),
            if (month.month != today.month || month.year != today.year || day != today) ...[WPill('Today', onTap: () => _pick(today)), const SizedBox(width: 8)],
            WRound(Icons.chevron_left_rounded, tip: 'Month before', size: 42, onTap: () => _month(-1)),
            const SizedBox(width: 8),
            WRound(Icons.chevron_right_rounded, tip: 'Next month', size: 42, onTap: () => _month(1)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(child: Text(weekdayNames[(first + i) % 7].substring(0, 3).toUpperCase(), style: wt(11.5, w: FontWeight.w700, c: W0.text3, spacing: 0.8))),
              ),
          ],
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: motion(context, const Duration(milliseconds: 260)),
          switchInCurve: W0.curve,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: Offset((c.key == ValueKey(month) ? 0.06 : -0.06) * way, 0), end: Offset.zero).animate(a),
              child: c,
            ),
          ),
          layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [...old, ?now]),
          child: Column(
            key: ValueKey(month),
            children: [
              for (var r = 0; r < ds.length; r += 7)
                Padding(
                  padding: const EdgeInsets.only(bottom: gap),
                  child: Row(
                    children: [
                      for (final (i, d) in ds.sublist(r, r + 7).indexed) ...[
                        if (i > 0) const SizedBox(width: gap),
                        Expanded(
                          child: _DayBox(d, _cal.days[d] ?? const [], inMonth: d.month == month.month, today: d == today, chosen: d == day, onTap: () => _pick(d), width: w, height: h),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dayList() {
    final l = _cal.days[day] ?? const <Airing>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(dayTitle(day), style: wt(22, w: FontWeight.w800)),
        const SizedBox(height: 2),
        Text([airWhen(day, today), if (l.isNotEmpty) l.length == 1 ? '1 title' : '${l.length} titles'].join('  ·  '), style: wt(14, c: W0.text2)),
        const SizedBox(height: 16),
        if (l.isEmpty) Text(_cal.loading ? 'Reading your series…' : 'Nothing of yours comes out this day.', style: wt(15, c: W0.text3)),
        for (final a in l)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _AiringCard(a, today: today, onTap: () => _open(a)),
          ),
      ],
    );
  }

  Widget _agenda(double side) {
    final ds = _cal.days.keys.where((d) => !d.isBefore(today)).toList()..sort();
    if (ds.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 90),
        child: Text(_cal.loading ? 'Reading your series…' : 'None of your series has a date ahead yet.', textAlign: TextAlign.center, style: wt(16, c: W0.text2)),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(side, 0, side, 40),
      itemCount: ds.length,
      itemBuilder: (_, i) {
        final d = ds[i];
        final newMonth = i == 0 || ds[i - 1].month != d.month || ds[i - 1].year != d.year;
        final ink = d == today ? context.accent : W0.text;
        return Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (newMonth)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 22, bottom: 14),
                    child: Text('${monthNames[d.month - 1]} ${d.year}', style: wt(24, w: FontWeight.w800)),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 64,
                      child: Column(
                        children: [
                          Text(weekdayNames[d.weekday % 7].substring(0, 3).toUpperCase(), style: wt(12, w: FontWeight.w700, c: d == today ? ink : W0.text3, spacing: 0.8)),
                          Text('${d.day}', style: wt(32, w: FontWeight.w800, c: ink, height: 1.1)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        children: [
                          for (final a in _cal.days[d]!)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _AiringCard(a, today: today, onTap: () => _open(a)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A picture that fills its place, or the quiet card colour.
Widget _pic(Iterable<String> urls, double width, {bool wide = false}) {
  if (urls.isEmpty) return const ColoredBox(color: W0.card);
  final u = watchArt(webArt(urls.first), wide: wide && width > 400), next = _pic(urls.skip(1), width, wide: wide);
  return u == null ? next : NetImage(u, failed: next, cacheWidth: (width * 2).clamp(160, 900).round());
}

/// A day: its first title's picture fills it, its number over it, how many more in the corner.
class _DayBox extends StatelessWidget {
  const _DayBox(this.d, this.l, {required this.inMonth, required this.today, required this.chosen, required this.onTap, required this.width, required this.height});
  final DateTime d;
  final List<Airing> l;
  final bool inMonth, today, chosen;
  final VoidCallback onTap;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final r = width > 90 ? 12.0 : 9.0;
    final accent = context.accent;
    return Semantics(
      button: true,
      selected: chosen,
      label: '${dayTitle(d)}, ${l.isEmpty ? 'nothing' : l.length == 1 ? '1 title' : '${l.length} titles'}',
      excludeSemantics: true,
      child: WFocus(
        key: ValueKey('calendar ${d.year}-${d.month}-${d.day}'),
        onTap: onTap,
        radius: r,
        builder: (_, lit) => Opacity(
          opacity: inMonth ? 1 : 0.32,
          child: Container(
            height: height,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: lit ? W0.hover : null,
              border: chosen ? Border.all(color: W0.text, width: 2.2) : (today ? Border.all(color: accent, width: 1.8) : null),
            ),
            decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(r)),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (l.isNotEmpty) ...[
                  _pic(width > height ? l.first.wides : [l.first.show.poster, ...l.first.wides], width),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, 0.45, 1], colors: [Color(0xB3000000), Color(0x00000000), Color(0x59000000)]),
                    ),
                  ),
                ],
                Positioned(
                  left: 7,
                  top: 6,
                  child: today
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(9)),
                          child: Text('${d.day}', style: wt(13, w: FontWeight.w800, c: onAccent(accent))),
                        )
                      : Text('${d.day}', style: wt(14, w: FontWeight.w700, c: l.isEmpty ? W0.text3 : W0.text)),
                ),
                if (l.any((a) => a.tag != AirTag.none))
                  Positioned(
                    right: 8,
                    top: 10,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: accent, shape: BoxShape.circle, border: Border.all(color: Colors.black54, width: 0.5)),
                    ),
                  ),
                if (l.length > 1)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(9)),
                      child: Text('+${l.length - 1}', style: wt(12, w: FontWeight.w800)),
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

/// A title on its day: its picture, what it is, when.
class _AiringCard extends StatelessWidget {
  const _AiringCard(this.a, {required this.today, required this.onTap});
  final Airing a;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = context.accent;
    final seen = !a.show.film && context.store.watchedVideos(a.show.type, a.show.id).containsAll(a.eps.map((e) => e.id));
    final line = a.show.film
        ? 'Release day'
        : [
            a.code,
            if (a.eps.length == 1 && a.first.title.isNotEmpty) a.first.title,
            if (a.eps.length > 1) '${a.eps.length} episodes',
          ].join('  ·  ');
    final tag = switch (a.tag) {
      AirTag.premiere => 'Premiere',
      AirTag.season => 'New season',
      AirTag.film => 'Film',
      AirTag.none => null,
    };
    return WFocus(
      onTap: onTap,
      radius: 14,
      builder: (_, lit) => AnimatedContainer(
        duration: motion(context, W0.focus),
        height: 88,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: lit ? W0.variant : W0.raised, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            SizedBox(
              width: 150,
              height: 88,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _pic(a.wides, 150, wide: true),
                  if (seen)
                    const Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: EdgeInsets.all(7),
                        child: CircleAvatar(radius: 11, backgroundColor: Color(0xCC000000), child: Icon(Icons.check_rounded, size: 15, color: Color(0xFF34C759))),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.show.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(16, w: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(13.5, c: W0.text2)),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      if (tag != null) ...[Flexible(child: _pill(tag, accent, onAccent(accent))), const SizedBox(width: 6)],
                      Flexible(child: _pill(airWhen(a.day, today), const Color(0x26FFFFFF), W0.text)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }

  static Widget _pill(String s, Color bg, Color ink) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
    child: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, w: FontWeight.w700, c: ink)),
  );
}

import 'package:flutter/material.dart';

import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show TvStart, isTv;

// The Sports page's refresh key, reached through here.
export 'sports_refresh.dart' show RefreshScoresKey;

/// Days ahead the score feed keeps ready, besides today.
const daysAhead = 7;

/// Days ahead with a place of their own in the row: tomorrow and the day after.
const daysShown = 2;

/// The day row's height, under the tabs and any row of leagues.
const dayRowH = 50.0;

const _week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// "Today", "Tomorrow", "Yesterday" or "Thu, Nov 5".
String dayLabel(DateTime d) {
  final t = dayOnly(DateTime.now());
  final gap = (dayOnly(d).difference(t).inHours / 24).round();
  return switch (gap) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => '${_week[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}',
  };
}

/// Whether a day's games have to be read from the score feed first, because
/// only today and the week ahead are kept ready.
bool dayNeedsFetch(DateTime d) {
  final t = dayOnly(DateTime.now());
  return d.isBefore(t) || d.isAfter(DateTime(t.year, t.month, t.day + daysAhead));
}

/// Sports by day: All, today, tomorrow and the day after, then a button for
/// any date.
/// A date picked there shows as one more choice in the row.
class DayBar extends StatelessWidget {
  const DayBar({super.key, required this.value, required this.onPick});
  final DateTime? value;
  final ValueChanged<DateTime?> onPick;

  Future<void> _choose(BuildContext context) async {
    final got = await showDialog<DateTime>(context: context, builder: (_) => _DayPicker(value ?? dayOnly(DateTime.now())));
    if (got != null) onPick(dayOnly(got));
  }

  @override
  Widget build(BuildContext context) {
    final t = dayOnly(DateTime.now());
    final days = [for (var i = 0; i <= daysShown; i++) DateTime(t.year, t.month, t.day + i)];
    final v = value;
    final other = v != null && !days.contains(v);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
      child: Row(
        children: [
          Flexible(
            child: Strip0(
              child: Picker0<DateTime?>(items: {null: 'All', for (final d in days) d: dayLabel(d), if (other) v: dayLabel(v)}, value: v, onPick: onPick),
            ),
          ),
          const SizedBox(width: 8),
          Tag('Pick a date', icon: Icons.calendar_month_outlined, on: other, onTap: () => _choose(context)),
        ],
      ),
    );
  }
}

// The day or year under a remote's focus, strong enough to see across a room.
final _lit = WidgetStateProperty.resolveWith<Color?>((s) => s.contains(WidgetState.focused) ? Ink0.text.withValues(alpha: 0.4) : null);
final _tvDays = DatePickerThemeData(dayOverlayColor: _lit, yearOverlayColor: _lit);

/// A month to pick a day from. Pressing a day shows it at once, and Today,
/// beside Cancel, goes straight to today's games.
class _DayPicker extends StatefulWidget {
  const _DayPicker(this.start);
  final DateTime start;
  @override
  State<_DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<_DayPicker> {
  DateTime get _on => widget.start;

  // Picking a year also reports a date, right after the month moves. That one
  // only moves the calendar; a day pressed afterwards closes it.
  bool _moved = false;

  void _month(DateTime month) {
    _moved = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _moved = false);
  }

  void _day(DateTime d) {
    if (_moved) return;
    Navigator.of(context).pop(d);
  }

  @override
  Widget build(BuildContext context) {
    final t = dayOnly(DateTime.now());
    final close = Navigator.of(context);
    final today = TextButton.icon(onPressed: () => close.pop(t), icon: const Icon(Icons.today_rounded, size: 18), label: const Text('Today'));
    final cancel = TextButton(onPressed: () => close.pop(), child: const Text('Cancel'));
    final month = CalendarDatePicker(
      initialDate: _on,
      currentDate: t,
      firstDate: DateTime(t.year - 1, t.month, t.day),
      lastDate: DateTime(t.year + 1, t.month, t.day),
      onDisplayedMonthChanged: _month,
      onDateChanged: _day,
    );
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 560,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 170,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 12, 20),
                child: Column(
                  // Sized to its words, or it would stretch the dialog to the
                  // window's full height.
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Show games on', style: ts(13.5, w: FontWeight.w500, c: Ink0.dim)),
                    const SizedBox(height: 18),
                    Text('${_week[_on.weekday - 1]},\n${_months[_on.month - 1]} ${_on.day}', style: ts(30, w: FontWeight.w500)),
                    // In the month, a remote's arrows move the day and never
                    // leave it, so on a TV these sit here, where focus starts.
                    // Back cancels too.
                    if (isTv) ...[const SizedBox(height: 22), TvStart(child: today), const SizedBox(height: 6), cancel],
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 14, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isTv) Theme(data: Theme.of(context).copyWith(datePickerTheme: _tvDays), child: month) else month,
                    if (!isTv) Row(children: [today, const Spacer(), cancel]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

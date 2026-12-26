// Movies & Shows' Holiday and Year menus (the owner, 2026-12-26: the TV had Christmas and the others, the PC
// didn't, and he wanted a year too). Pure Dart, no widgets.

/// A holiday in the Holiday menu, by its month and day, and TMDB's keywords for it. TMDB keeps keywords by number,
/// so the number is asked by name (see `vesper_catalog.dart`).
class WatchHoliday {
  const WatchHoliday(this.id, this.label, this.month, this.day, this.words);
  final String id;
  final String label;
  final int month;
  final int day;
  final List<String> words;
}

const watchHolidays = [
  WatchHoliday('newyear', "New Year's", 1, 1, ["new year's eve", "new year's day", 'new year']),
  WatchHoliday('valentine', "Valentine's Day", 2, 14, ["valentine's day"]),
  WatchHoliday('easter', 'Easter', 4, 5, ['easter']),
  WatchHoliday('july4', '4th of July', 7, 4, ['4th of july', 'fourth of july', 'independence day']),
  WatchHoliday('halloween', 'Halloween', 10, 31, ['halloween']),
  WatchHoliday('muertos', 'Day of the Dead', 11, 2, ['dia de los muertos', 'día de los muertos', 'day of the dead']),
  WatchHoliday('thanksgiving', 'Thanksgiving', 11, 25, ['thanksgiving']),
  WatchHoliday('hanukkah', 'Hanukkah', 12, 14, ['hanukkah', 'chanukah']),
  WatchHoliday('christmas', 'Christmas', 12, 25, ['christmas']),
];

/// The holidays as the menu lists them on [today]: the nearest first. One just past counts for two weeks,
/// since Christmas films are still watched on the 26th.
List<WatchHoliday> watchHolidaysFrom(DateTime today) {
  final day = DateTime.utc(today.year, today.month, today.day);
  int until(WatchHoliday h) {
    var d = DateTime.utc(day.year, h.month, h.day).difference(day).inDays;
    if (d > 351) d -= 365; // last year's, seen from the first days of January
    if (d < -14) d += 365;
    return d;
  }

  return [...watchHolidays]..sort((a, b) => until(a).abs().compareTo(until(b).abs()));
}

/// The Year menu: each year back to 2000, then whole decades ("1990s").
List<String> watchYears(DateTime today) => [
  for (var y = today.year; y >= 2000; y--) '$y',
  for (var d = 1990; d >= 1920; d -= 10) '${d}s',
];

/// The first and last year [choice] ("2019", "1990s") stands for, or null when it is neither.
(int, int)? watchYearSpan(String choice) {
  final m = RegExp(r'^(\d{4})(s?)$').firstMatch(choice);
  if (m == null) return null;
  final from = int.parse(m[1]!);
  return (from, m[2]!.isEmpty ? from : from + 9);
}

/// Whether a title's own year line ("2019", "2019–2023") starts within [choice].
bool watchYearFits(String? releaseInfo, String choice) {
  final span = watchYearSpan(choice);
  final y = int.tryParse(RegExp(r'\d{4}').firstMatch(releaseInfo ?? '')?[0] ?? '');
  return span == null || (y != null && y >= span.$1 && y <= span.$2);
}

/// TMDB's settings for the years [choice] stands for, among films or series.
Map<String, String> watchYearParams(String choice, {required bool series}) {
  final span = watchYearSpan(choice);
  if (span == null) return {};
  final by = series ? 'first_air_date' : 'primary_release_date';
  return {'$by.gte': '${span.$1}-01-01', '$by.lte': '${span.$2}-12-31'};
}

/// The numbers of the keywords in a reply of TMDB's keyword search that are exactly one of [words].
List<int> watchKeywordIds(Object? reply, List<String> words) {
  String plain(String s) => s.toLowerCase().replaceAll('’', "'").trim();
  return [
    for (final k in reply is Map && reply['results'] is List ? reply['results'] as List : const [])
      if (k is Map && k['id'] is int && k['name'] is String && words.contains(plain(k['name'] as String))) k['id'] as int,
  ];
}

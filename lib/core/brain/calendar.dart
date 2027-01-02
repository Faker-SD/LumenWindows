/// The calendar's rules, pure, the same on the PC, the phone and the TV: what of yours comes out on which day.
library;

/// What makes a day's title stand out.
enum AirTag { none, premiere, season, film }

/// An episode as the calendar keeps it.
class AirEp {
  final String id, title, still, released;
  final int season, episode;
  const AirEp(this.id, this.season, this.episode, this.title, this.still, this.released);

  List<Object> toJson() => [id, season, episode, title, still, released];
  static AirEp of(List j) => AirEp('${j[0]}', (j[1] as num).toInt(), (j[2] as num).toInt(), '${j[3]}', '${j[4]}', '${j[5]}');
}

/// A series (or a film) of yours with what it has coming out and had lately.
class AirShow {
  final String id, type, name, poster, back;
  final List<AirEp> eps;

  /// When its add-on was last asked, in ms.
  final int at;
  const AirShow(this.id, this.type, this.name, this.poster, this.back, this.eps, this.at);
  bool get film => type == 'movie';

  Map<String, Object> toJson() => {'id': id, 'type': type, 'name': name, 'poster': poster, 'back': back, 'at': at, 'eps': [for (final e in eps) e.toJson()]};
  static AirShow of(Map j) => AirShow('${j['id']}', '${j['type']}', '${j['name']}', '${j['poster'] ?? ''}', '${j['back'] ?? ''}', [for (final e in (j['eps'] ?? []) as List) AirEp.of(e as List)], (j['at'] as num?)?.toInt() ?? 0);
}

/// One title on one day: an episode, or several of it out together.
class Airing {
  final AirShow show;
  final DateTime day;
  final List<AirEp> eps;
  const Airing(this.show, this.day, this.eps);

  AirEp get first => eps.first;

  AirTag get tag {
    if (show.film) return AirTag.film;
    if (first.episode != 1) return AirTag.none;
    return first.season == 1 ? AirTag.premiere : AirTag.season;
  }

  /// "S2 E4", "S2 E1–E8"; nothing for a film.
  String get code {
    if (show.film) return '';
    final a = first, b = eps.last;
    if (eps.length == 1) return 'S${a.season} E${a.episode}';
    return a.season == b.season ? 'S${a.season} E${a.episode}–E${b.episode}' : 'S${a.season} E${a.episode} – S${b.season} E${b.episode}';
  }

  /// The wide picture: the episode's own when it's alone, else the show's.
  String get wide => wides.firstOrNull ?? '';

  /// All it could be, the next one tried when there's nothing at the first: add-ons give an address either way (the
  /// owner, 2027-01-01: a series just out was an empty square).
  List<String> get wides => {
        if (eps.length == 1) first.still,
        show.back,
        if (RegExp(r'^tt\d+$').hasMatch(show.id)) 'https://images.metahub.space/background/medium/${show.id}/img',
        show.poster,
      }.where((u) => u.isNotEmpty).toList();
}

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// The day something comes out here. One with its hour is turned to this place's time (a show at 9 pm in New York is
/// written as the next day's 2 am in UTC); one at midnight sharp is only a date, and stays that date.
DateTime? airDay(String released) {
  final t = DateTime.tryParse(released);
  if (t == null || t.year < 1900) return null;
  if (!t.isUtc) return dayOf(t);
  if (t.hour == 0 && t.minute == 0) return DateTime(t.year, t.month, t.day);
  return dayOf(t.toLocal());
}

/// Every day's titles, each once a day with all its episodes of that day; the specials (season 0) are left out.
Map<DateTime, List<Airing>> airings(Iterable<AirShow> shows) {
  final out = <DateTime, List<Airing>>{};
  for (final s in shows) {
    final days = <DateTime, List<AirEp>>{};
    for (final e in s.eps) {
      if (!s.film && e.season <= 0) continue;
      final d = airDay(e.released);
      if (d != null) (days[d] ??= []).add(e);
    }
    days.forEach((d, l) {
      l.sort((a, b) => a.season != b.season ? a.season - b.season : a.episode - b.episode);
      (out[d] ??= []).add(Airing(s, d, l));
    });
  }
  // what's new first (a premiere, a new season, a film), then by name
  for (final l in out.values) {
    l.sort((a, b) {
      final x = a.tag == AirTag.none ? 1 : 0, y = b.tag == AirTag.none ? 1 : 0;
      return x != y ? x - y : a.show.name.toLowerCase().compareTo(b.show.name.toLowerCase());
    });
  }
  return out;
}

/// The month's weeks as whole rows, from [firstWeekday] (0 Sunday, 1 Monday), the days around it included.
List<DateTime> monthDays(int year, int month, {int firstWeekday = 0}) {
  final one = DateTime(year, month, 1);
  final lead = (one.weekday % 7 - firstWeekday + 7) % 7;
  final n = DateTime(year, month + 1, 0).day;
  final rows = ((lead + n) / 7).ceil();
  return [for (var i = 0; i < rows * 7; i++) DateTime(year, month, 1 - lead + i)];
}

/// Whole days from [today] to [day] (a day of 23 or 25 hours counts as one).
int daysTo(DateTime day, DateTime today) => DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

/// "Today", "Tomorrow", "In 3 days", "Yesterday", "3 days ago".
String airWhen(DateTime day, DateTime today) {
  final n = daysTo(day, today);
  return switch (n) { 0 => 'Today', 1 => 'Tomorrow', -1 => 'Yesterday', > 1 => 'In $n days', _ => '${-n} days ago' };
}

/// How long its add-on isn't asked again: a day; a week for one with nothing ahead and nothing lately.
int askAgainMs(AirShow s, DateTime now) {
  const day = 86400000;
  for (final e in s.eps) {
    final d = airDay(e.released);
    if (d != null && daysTo(d, now) > -120) return day;
  }
  return 7 * day;
}

/// Only what the calendar can show is kept: a year back and all that's ahead.
bool worthKeeping(String released, DateTime now) {
  final d = airDay(released);
  return d != null && daysTo(d, now) > -370;
}

const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const weekdayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
String dayTitle(DateTime d) => '${weekdayNames[d.weekday % 7]}, ${monthNames[d.month - 1]} ${d.day}';

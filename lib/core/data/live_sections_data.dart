import '../store.dart';
import 'channel_data.dart';
import 'explore_data.dart';

// A channel that only marks where a part of a group starts, as ###### UK ######.
final _mark = RegExp(r'^\s*[#=*~\-_|]{2,}\s*(.*?)\s*[#=*~\-_|]{2,}\s*$');

/// The words of a marking channel, as UK for ###### UK ######, or null when
/// [title] is an ordinary channel.
String? sectionName(String title) {
  final m = _mark.firstMatch(title);
  return m == null || m[1]!.isEmpty ? null : m[1];
}

/// One part of a group, from its marking channel to the next one.
class LiveSection {
  LiveSection(this.id, this.name, this.at, this.end, this.country);
  final String id;
  final String name;

  /// The marking channel's place in the list, and the place after its last channel.
  final int at;
  final int end;
  final Country? country;
  int get size => end - at - 1;
}

/// The parts of a group whose channels are split by marking channels, as
/// World Live Sports is by country. Shut parts show only their marking row.
class LiveSections {
  LiveSections(this.list, this.total);
  final List<LiveSection> list;
  final int total;

  /// How many rows show with [shut] parts closed.
  int count(Set<String> shut) => total - list.fold<int>(0, (n, s) => n + (shut.contains(s.id) ? s.size : 0));

  /// The place in the whole list of the [i]th row that shows.
  int at(int i, Set<String> shut) {
    var skipped = 0;
    for (final s in list) {
      if (i + skipped <= s.at) break;
      if (shut.contains(s.id)) skipped += s.size;
    }
    return i + skipped;
  }

  /// The row that shows for a place in the whole list, or null when it is shut away.
  int? shown(int place, Set<String> shut) {
    var skipped = 0;
    for (final s in list) {
      if (place <= s.at) break;
      if (!shut.contains(s.id)) continue;
      if (place < s.end) return null;
      skipped += s.size;
    }
    return place - skipped;
  }

  LiveSection? markAt(int place) => list.where((s) => s.at == place).firstOrNull;

  /// The part a place in the whole list belongs to.
  LiveSection? partOf(int place) => list.where((s) => s.at < place && place < s.end).firstOrNull;
}

extension LiveSectionsData on Store {
  /// The parts of one group, read from its marking channels. Null for the
  /// whole list, a filtered list, or a group with fewer than two marks.
  LiveSections? sectionsOf(ChannelView v) {
    // One group, a country's list or All channels; never a filtered, starred or recent list.
    if (v.myGroup != null || v.filter.isNotEmpty || v.starred || v.recent || (v.where != null && foldKeyOf(v.where) == null)) return null;
    final rows = [
      for (final r in markRowsOn(db, v))
        if (sectionName('${r['title']}') ?? sectionName('${r['name']}') case final n?) (r['id'] as String, n, r['pos'] as int, r['last'] as int),
    ];
    if (rows.length < 2) return null;
    final total = channelTotal(v);
    return LiveSections([
      for (var k = 0; k < rows.length; k++)
        // A part ends at the next mark, or where its group ends, whichever comes first.
        LiveSection(rows[k].$1, rows[k].$2, rows[k].$3, [if (k + 1 < rows.length) rows[k + 1].$3, rows[k].$4, total].reduce((a, b) => a < b ? a : b), countryOf(rows[k].$2)),
    ], total);
  }
}

extension QuietPref on Store {
  /// Keeps a preference that only one screen reads, as which folds are open,
  /// without telling the rest of the app: nothing else needs to redraw for it.
  void keepQuiet(String name, String value) => db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [name, value]);
}

import 'package:sqlite3/sqlite3.dart';

import '../data/channel_data.dart' show groupKind;
import '../data/guide_data.dart' show GuideIndex;
import '../db.dart';
import '../sources/normalize.dart';
import 'guide_match.dart';
import 'scores.dart';

final _countryPrefix = RegExp(r'^(us|usa|uk|ca|au|de|fr|es|it|nl|se|no|dk|pl|pt|br|mx|ar|in|tr|gr) ');

/// Stamps which live channels have no guide entry to find: events, 24/7 loops
/// and radio, by their own name or their group's. Like `markAdult`, it only
/// writes rows whose answer changed.
/// Whether a channel in a group of [kind], from [groupKind], has nothing to match.
bool noGuideIn(String name, String? kind) => needsNoGuide(name, radio: kind == 'Radio') || kind == 'Events and 24/7';

void markNoGuide(Database db, {int? sourceId}) {
  final rows = db.select(
    "SELECT i.id, i.name, i.no_guide, c.name AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id WHERE i.kind = 'live' ${sourceId == null ? '' : 'AND i.source_id = ?'}",
    [?sourceId],
  );
  final set = db.prepare('UPDATE item SET no_guide = ? WHERE id = ?');
  try {
    for (final r in rows) {
      final on = noGuideIn(r['name'] as String, r['grp'] == null ? null : groupKind(r['grp'] as String)) ? 1 : 0;
      if (on != r['no_guide']) set.execute([on, r['id']]);
    }
  } finally {
    set.close();
  }
}

/// Links channels the provider left unmatched, strongest evidence first, and
/// records how each was made so weak matches can be reviewed. Hand-set links stay.
/// A name that matches a guide in the channel's own country links on its own,
/// as `auto`. A weaker guess links as `token`, and is judged again on the next
/// run, so one that turns out to be another country's station comes off.
int linkGuide(Database db, int sourceId) {
  final known = {for (final r in q(db, 'SELECT DISTINCT guide_id FROM listing')) r['guide_id'] as String};
  // Only guides with listings: a link to a guide with nothing in it shows nothing.
  final byName = <String, String>{};
  final namesOf = <String, List<String>>{};
  final entries = <(String, String)>[];
  for (final g in q(db, 'SELECT g.name, g.guide_id FROM guide_name g WHERE $usableGuide')) {
    final id = g['guide_id'] as String;
    if (!known.contains(id)) continue;
    final name = g['name'] as String;
    byName[name] = id;
    (namesOf[id] ??= []).add(name);
    entries.add((name, id));
  }
  final index = GuideIndex(entries);
  final byId = {for (final id in known) norm(id): id};
  final channels = q(db, "SELECT i.id, i.name, i.feed, i.title, i.guide_id, i.guide_how, c.name AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id WHERE i.source_id = ? AND i.kind = 'live'", [sourceId]);
  final set = db.prepare('UPDATE item SET guide_id = ?, guide_how = ? WHERE id = ?');
  var linked = 0;
  db.execute('BEGIN');
  try {
    for (final c in channels) {
      final how = c['guide_how'] as String?;
      if (how == 'manual') continue;
      final current = c['guide_id'] as String?;
      final feed = (c['feed'] as String?) ?? '';
      final country = channelCountry(c['grp'] as String?, c['name'] as String?);
      final plus = '${c['title'] ?? ''}'.contains('+');
      if (current != null && known.contains(current)) {
        if (how == null) {
          set.execute([current, 'id', c['id']]);
          continue;
        }
        if (how != 'token') continue;
        // A guess from an earlier run, judged again with what is known now.
        final (id, now) = _find(null, feed, country, plus, byId, byName, index);
        if (id != null && (id != current || now != how)) {
          set.execute([id, now, c['id']]);
          linked++;
        } else if (id == null && (namesOf[current] ?? const []).every((n) => guideScore(feed, n, country: country, plus: plus) < 50)) {
          set.execute([null, null, c['id']]);
        }
        continue;
      }
      final (id, found) = _find(current, feed, country, plus, byId, byName, index);
      if (id != null) {
        set.execute([id, found, c['id']]);
        linked++;
      }
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  } finally {
    set.close();
  }
  return linked;
}

(String?, String?) _find(String? current, String feed, String? country, bool plus, Map<String, String> byId, Map<String, String> byName, GuideIndex index) {
  if (current != null) {
    final id = byId[norm(current)];
    if (id != null) return (id, 'id_norm');
  }
  if (feed.isEmpty) return (null, null);
  bool fits(String name) {
    final theirs = guideWords(name).country;
    return country == null || country == regionOnly || theirs == null || theirs == country;
  }

  if (byName[feed] != null && fits(feed)) return (byName[feed], 'name');
  final bare = feed.replaceFirst(_countryPrefix, '');
  if (bare != feed && byName[bare] != null) return (byName[bare], 'name_bare');

  final hits = index.suggest(feed, limit: 3, country: country, plus: plus);
  final top = hits.firstOrNull;
  if (top == null) return (null, null);
  // Another guide just as good, unless it is the same station under another id.
  final doubt = hits.skip(1).any((h) => h.score == top.score && !sameStation(h.name, top.name));
  if (top.score >= guideSure && !doubt) return (top.guideId, 'auto');
  if (top.score >= Score.linkTokenMatch && !doubt) return (top.guideId, 'token');
  return (null, null);
}

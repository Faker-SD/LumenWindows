part of 'lumen_sync.dart';

/// Pins made on this PC, on the account the phone's and the TV's way (the owner, 2026-12-03: pinned on
/// the PC, missing on the phone): each pinned channel as "n:<its name>" and "k:<its card>|<country>",
/// with "league:<the competition>". What this PC added since last time goes up, and what it took off
/// comes off; the others' pins stay.
extension LumenPins on LumenSync {
  Set<String> _pinsHere() {
    final out = <String>{};
    for (final r in s.db.select("SELECT name, value FROM pref WHERE name LIKE 'sports.pins.%'")) {
      final league = lumenLeague(('${r['name']}').substring('sports.pins.'.length));
      for (final id in '${r['value'] ?? ''}'.split('\n')) {
        if (id.isEmpty) continue;
        final rows = s.db.select("SELECT i.name, COALESCE(c.name, '') AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id WHERE i.id = ?", [id]);
        if (rows.isEmpty) continue;
        final name = '${rows.first['name'] ?? ''}', grp = '${rows.first['grp'] ?? ''}';
        if (name.isEmpty) continue;
        out.add('${byName(name)}\tleague:$league');
        final card = byCard(name, channelCountry(name, grp));
        if (card != null) out.add('$card\tleague:$league');
      }
    }
    return out;
  }

  /// The account's Sports with this PC's pin changes in them, or null when none.
  Map<String, Object?>? _pinsUp(Object? theirs) {
    if (s.kidsMode) return null;
    Object? m = theirs;
    if (m is String) {
      try {
        m = jsonDecode(m);
      } on Object {
        m = null;
      }
    }
    final sports = m is Map ? {for (final e in m.entries) '${e.key}': e.value} : <String, Object?>{};
    final mine = _pinsHere();
    final raw = s.pref('lumen.pins_sent');
    final sent = raw == null ? null : {for (final x in (jsonDecode(raw) as List)) '$x'};
    s.setPref('lumen.pins_sent', jsonEncode(mine.toList()..sort()));
    final have = [for (final x in (sports['sports_pins'] is List ? sports['sports_pins'] as List : const [])) '$x'];
    // the first time: this PC's pins all added; after, only what changed here
    final added = sent == null ? mine : mine.difference(sent);
    final gone = sent == null ? <String>{} : sent.difference(mine);
    final result = [...have.where((x) => !gone.contains(x)), ...added.where((x) => !have.contains(x))];
    if (result.length == have.length && result.every(have.contains)) return null;
    sports['sports_pins'] = result;
    return sports;
  }
}

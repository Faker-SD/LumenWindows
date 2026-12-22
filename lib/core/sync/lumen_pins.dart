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
    var changed = !(result.length == have.length && result.every(have.contains));
    if (changed) sports['sports_pins'] = result;
    if (_mirror || _takingAll) changed = _sportsShared(sports) || changed;
    return changed ? sports : null;
  }

  /// The sports and competitions off, and their order, the same here as on the phone and the TV (the owner,
  /// 2026-12-22): what changed here goes up, the account's comes here. The first time the account's leads.
  bool _sportsShared(Map<String, Object?> sports) {
    var changed = false;
    // off
    final mine = s.sharedHidden;
    final raw = s.pref('lumen.hidden_sent');
    final sent = raw == null ? null : {for (final x in (jsonDecode(raw) as List)) '$x'};
    final theirs = sports['sports_hidden'] is List ? {for (final x in sports['sports_hidden'] as List) '$x'} : null;
    final Set<String> result;
    if (theirs == null) {
      result = mine;
    } else if (sent == null) {
      result = theirs;
    } else {
      result = {...theirs.difference(sent.difference(mine)), ...mine.difference(sent)};
    }
    if (theirs == null || result.length != theirs.length || !result.every(theirs.contains)) {
      sports['sports_hidden'] = result.toList();
      changed = true;
    }
    if (result.length != mine.length || !result.every(mine.contains)) s.takeHidden(result);
    s.setPref('lumen.hidden_sent', jsonEncode(s.sharedHidden.toList()..sort()));
    // order: moved here, it goes up; moved there (and not here since), the account's shows here
    final own = s.ownSportsOrder, ownSent = s.pref('lumen.order_sent');
    final theirOrder = jsonEncode(sports['league_order']);
    if (ownSent != null && own != ownSent && own.replaceAll('|', '').isNotEmpty) {
      sports['league_order'] = s.sharedOrder;
      changed = true;
    } else if (theirOrder != s.pref('lumen.order_seen') && sports['league_order'] is List && own.replaceAll('|', '').isNotEmpty) {
      s.dropOwnSportsOrder();
    }
    s.setPref('lumen.order_sent', s.ownSportsOrder);
    s.setPref('lumen.order_seen', jsonEncode(sports['league_order']));
    return changed;
  }
}

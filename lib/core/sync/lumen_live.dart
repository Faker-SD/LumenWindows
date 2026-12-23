import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/live_share_data.dart';
import '../data/profile_data.dart' show ProfileData;
import '../log.dart';
import '../store.dart';
import 'vesper_account.dart';

// Live TV the same on every device, as a professional app keeps it (the owner, 2026-12-21: "como Netflix"):
// each thing on its own, with the time it was changed. A change here goes to the account two seconds
// later; the account's are read every 30 seconds while Lumen is open. The newer change wins, thing by
// thing, so two devices never undo each other, and one that missed a round sends its changes again on
// the next. The row "live", shared with the TV (LiveShare.java) and the phone (live_share.dart).
//
// Things: "fav:" + channel name key, "hid:" + channel name key, "grp:" + folder, "order" (the countries, since
// 2026-12-22); each {"v": value or null (taken off), "at": ms}. The TV's and the phone's others (the names, a country
// switched off) are kept as they come and not touched here: a country hidden there hides its folders,
// which come here as "grp:". Nothing is read, sent or changed while a Kids profile is on.

/// Where the last round's things are kept, with their times.
const _statePref = 'lumen.live_share';
// v2: countries named by their fold's code since 3.38; a new name so the first round takes the account's order
const _orderPref = 'lumen.live_order_own2';

class LumenLive {
  LumenLive._(this.s);
  final Store s;
  static LumenLive? _one;

  static void start(Store s) {
    if (_one != null) return;
    final one = _one = LumenLive._(s);
    s.addListener(one._moved);
    one._every = Timer.periodic(const Duration(seconds: 30), (_) => one.run());
    Timer(const Duration(seconds: 8), one.run);
  }

  // ignore: unused_field
  Timer? _every;
  Timer? _soon;
  bool _running = false, _applying = false;
  String _seen = '';
  String _orderSaid = '';
  int _orderAt = 0;

  // Every live channel's name key here, read again only when the channels changed.
  Set<String> _known = const {};
  String _knownFor = '';
  Set<String> _knownNames() {
    final at = '${s.sql("SELECT count(*) n, max(seen_at) m FROM item WHERE kind = 'live'").first.values}';
    if (at != _knownFor) {
      _known = s.liveShareNames();
      _knownFor = at;
    }
    return _known;
  }

  static bool _mine(String k) => k.startsWith('fav:') || k.startsWith('hid:') || k.startsWith('grp:') || k == 'order';

  // Any change in Lumen: the things looked at two seconds later, sent only when they changed.
  void _moved() {
    if (_applying || s.closed) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () {
      if (s.closed || s.kidsMode) return;
      final now = jsonEncode(_sorted(_here()));
      if (now != _seen) unawaited(run());
    });
  }

  Map<String, Object> _here() => s.liveShareHere();

  static Map<String, Object> _values(Map<String, dynamic> state) => {
    for (final e in state.entries)
      if (e.value is Map && (e.value as Map)['v'] != null && (e.value as Map)['v'] != false) e.key: (e.value as Map)['v'] as Object,
  };

  static Map<String, Object?> _sorted(Map<String, Object?> m) => {for (final k in (m.keys.toList()..sort())) k: m[k]};

  Future<void> run() async {
    if (_running || s.closed || s.kidsMode) return;
    _running = true;
    try {
      await _once();
    } on Object catch (e) {
      vlog.info('account', 'Live TV sharing did not finish (${e.runtimeType})');
    } finally {
      _running = false;
    }
  }

  Future<void> _once() async {
    final a = await s.freshSession();
    if (a == null) return;
    Map<String, dynamic> state;
    try {
      state = Map<String, dynamic>.from(jsonDecode(s.pref(_statePref) ?? '{}') as Map);
    } on Object {
      state = {};
    }
    final first = state.isEmpty;
    final now = DateTime.now().millisecondsSinceEpoch;
    // what changed here since the last round, stamped now (the first round as old as can be: the account's lead)
    final mine = _here(), was = _values(state);
    final known = _knownNames();
    // the order counts as changed here only when it moved on this PC, not because this PC's countries
    // differ from the TV's (that stamped it new every round and undid a move made there: owner, 2026-12-22)
    final ownOrder = s.pref(_orderPref);
    for (final k in {...mine.keys, ...was.keys}) {
      if (k == 'order' && (ownOrder == null || ownOrder == jsonEncode(mine[k]))) continue;
      if (!_mine(k) || jsonEncode(mine[k]) == jsonEncode(was[k])) continue;
      // a channel this PC doesn't have (another list) isn't taken off by not being here
      if (mine[k] == null && k != 'order' && !k.startsWith('grp:') && !known.contains(k.substring(4))) continue;
      state[k] = {'v': mine[k], 'at': first ? 1 : now};
    }
    final head = {'apikey': s.syncKey, 'Authorization': 'Bearer ${a.access}', 'Content-Type': 'application/json'};
    final r = await http.get(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?select=value&key=eq.live'), headers: head).timeout(const Duration(seconds: 15));
    if (r.statusCode >= 300) {
      s.setPref(_statePref, jsonEncode(state));
      return;
    }
    final rows = jsonDecode(utf8.decode(r.bodyBytes)) as List;
    final theirs = rows.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(((rows.first as Map)['value'] as Map?)?['items'] as Map? ?? const {});
    // thing by thing, the newer wins (a tie: the account's)
    final merged = <String, dynamic>{};
    var send = false;
    for (final k in {...state.keys, ...theirs.keys}) {
      final m = state[k] as Map?, t = theirs[k] as Map?;
      final win = m == null ? t : t == null ? m : ((m['at'] as num?) ?? 0) > ((t['at'] as num?) ?? 0) ? m : t;
      if (win == null) continue;
      merged[k] = win;
      if (t == null || jsonEncode(t) != jsonEncode(win)) send = true;
    }
    final shown = _values(merged);
    _applying = true;
    try {
      _orderAt = ((merged['order'] as Map?)?['at'] as num?)?.toInt() ?? 0;
      _put(mine, shown, known);
    } finally {
      _applying = false;
    }
    s.setPref(_orderPref, jsonEncode(_here()['order']));
    _seen = jsonEncode(_sorted(_here()));
    if (send) {
      final w = await http
          .post(
            Uri.parse('${s.syncUrl}/rest/v1/lumen_state?on_conflict=user_id,key'),
            headers: {...head, 'Prefer': 'resolution=merge-duplicates,return=minimal'},
            body: jsonEncode([
              {'key': 'live', 'value': {'items': merged}, 'updated_at': DateTime.now().toUtc().toIso8601String()},
            ]),
          )
          .timeout(const Duration(seconds: 15));
      if (w.statusCode >= 300) vlog.info('account', 'Live TV sharing: the server didn\'t keep it (${w.statusCode})');
    }
    s.setPref(_statePref, jsonEncode(merged));
  }

  // The account's that differ from here, put here.
  void _put(Map<String, Object> mine, Map<String, Object> shown, Set<String> known) {
    // the countries' order, as the side's (a change on the phone, the TV or here)
    if (shown['order'] is List && jsonEncode(shown['order']) != jsonEncode(mine['order'])) {
      final order = [for (final x in shown['order'] as List) '$x'];
      s.liveSharePutOrder(order);
      // country codes only, for when the order seems not to arrive (the owner, 2026-12-22)
      final said = order.join(',');
      if (said != _orderSaid) {
        _orderSaid = said;
        vlog.info('account', 'Live TV: the countries\' order came from the account (${order.join(', ')}; set ${DateTime.fromMillisecondsSinceEpoch(_orderAt).toIso8601String()}); here now ${s.liveShareOrder().join(', ')}');
      }
    }
    final on = <String>{}, off = <String>{};
    for (final k in {...mine.keys, ...shown.keys}.where((k) => _mine(k) && k != 'order')) {
      final a = mine.containsKey(k), b = shown.containsKey(k);
      // a channel this PC doesn't have: nothing to do
      if (a != b && (k.startsWith('grp:') || known.contains(k.substring(4)))) (b ? on : off).add(k);
    }
    if (on.isNotEmpty || off.isNotEmpty) s.liveSharePut(on, off);
  }
}

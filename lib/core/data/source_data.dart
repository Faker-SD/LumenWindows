import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../db.dart';
import '../sources/portal_client.dart';
import '../sources/tuner_client.dart';
import '../sources/failure.dart';
import '../net/live_proxy.dart' show markLiveHost;
import '../store.dart';
import 'settings_data.dart';

// What the Add a source methods and the source page need beyond the first box.

/// A server typed into a field of its own, with `http://` added and any page
/// taken off. Null when it can't be read as an address.
String? serverAddress(String text) {
  final g = guessSource(text);
  return switch (g.kind) {
    GuessKind.server || GuessKind.account => g.host,
    GuessKind.playlist => g.url?.replaceAll(RegExp(r'/+$'), ''),
    _ => null,
  };
}

const _noServer = 'That does not look like a server address.';

/// Server, username and password typed by hand.
SourceGuess loginGuess(String server, String user, String pass) {
  if (server.trim().isEmpty || user.trim().isEmpty || pass.isEmpty) return const SourceGuess(GuessKind.unknown, problem: 'Enter your server, username and password.');
  final host = serverAddress(server);
  if (host == null) return const SourceGuess(GuessKind.unknown, problem: _noServer);
  return SourceGuess(GuessKind.account, host: host, username: user.trim(), password: pass);
}

/// A portal address and a MAC address. The MAC goes in `password`, because it is
/// handled as one from here on.
SourceGuess portalGuess(String address, String mac) {
  if (address.trim().isEmpty || mac.trim().isEmpty) return const SourceGuess(GuessKind.unknown, problem: 'Enter the portal address and your MAC address.');
  final clean = cleanMac(mac);
  if (clean == null) return const SourceGuess(GuessKind.unknown, problem: 'A MAC address is six pairs of letters and digits, such as 00:1A:79:12:34:56.');
  if (Uri.tryParse(portalBase(address))?.host.isEmpty ?? true) return const SourceGuess(GuessKind.unknown, problem: _noServer);
  return SourceGuess(GuessKind.portal, host: portalBase(address), password: clean);
}

SourceGuess tunerGuess(String address) {
  if (address.trim().isEmpty) return const SourceGuess(GuessKind.unknown, problem: 'Enter your tuner\'s address.');
  final base = tunerBase(address);
  if (Uri.tryParse(base)?.host.isEmpty ?? true) return const SourceGuess(GuessKind.unknown, problem: _noServer);
  return SourceGuess(GuessKind.tuner, host: base);
}

SourceGuess fileGuess(String path) {
  final g = guessSource(path);
  if (g.kind == GuessKind.file) return g;
  return const SourceGuess(GuessKind.unknown, problem: 'Choose a playlist file on this device.');
}

/// A guide link with a login in it would be stored as typed, so it is refused.
String? guideProblem(String text) {
  if (text.trim().isEmpty) return null;
  final g = guessSource(text);
  if (g.kind == GuessKind.account) return 'That guide link has a login in it. Leave it out: an account brings its own guide.';
  return g.kind == GuessKind.playlist || g.kind == GuessKind.file || g.kind == GuessKind.server ? null : 'That guide link does not look right.';
}

/// What to store for a guide link or file that passed [guideProblem].
String? guideTarget(String text) {
  final g = guessSource(text);
  return g.url ?? g.host;
}

SourceCheck _judgeGuide(List<int> head) {
  if (head.isEmpty) return const SourceCheck(false, 'That guide is empty.');
  if (head.length > 1 && head[0] == 0x1f && head[1] == 0x8b) return const SourceCheck(true, 'Guide found.');
  final text = utf8.decode(head, allowMalformed: true).toLowerCase();
  if (text.contains('<tv') || text.contains('<?xml') && !text.contains('<html')) return const SourceCheck(true, 'Guide found.');
  if (text.contains('<html') || text.contains('<!doctype')) return const SourceCheck(false, 'That link opens a web page, not a guide.');
  return const SourceCheck(false, 'That does not look like an XMLTV guide.');
}

/// Reads only the start, which is enough to tell a guide from an error page.
Future<SourceCheck> checkGuide(String target, {http.Client? client}) async {
  markLiveHost(target);
  if (!target.startsWith('http')) {
    try {
      final f = File(target);
      if (!await f.exists()) return const SourceCheck(false, 'No file was found at that path.');
      return _judgeGuide(await f.openRead(0, 4096).expand((b) => b).toList());
    } catch (e) {
      return SourceCheck(false, plainError(e));
    }
  }
  final c = client ?? http.Client();
  try {
    final res = await c.send(http.Request('GET', Uri.parse(target))).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return SourceCheck(false, replyProblem(res.statusCode, headers: res.headers, login: false));
    final head = <int>[];
    await for (final chunk in res.stream) {
      head.addAll(chunk);
      if (head.length >= 4096) break;
    }
    return _judgeGuide(head);
  } catch (e) {
    return SourceCheck(false, plainError(e, address: target));
  } finally {
    c.close();
  }
}

/// When a source next reloads on its own, or null if that is by hand.
int? nextRefreshAt(Row0 r) {
  final hours = (r['refresh_hours'] as int?) ?? 0;
  final at = r['synced_at'] as int?;
  return hours <= 0 || at == null ? null : at + hours * 3600;
}

/// When its guide next reloads on its own schedule, if it has one.
int? nextGuideAt(Row0 r) {
  final hours = (r['guide_hours'] as int?) ?? 0;
  return hours <= 0 ? null : ((r['guide_at'] as int?) ?? nowS()) + hours * 3600;
}

/// `in 11 hr 56 min`, or `soon` once it is due.
String untilText(int at) {
  final gap = at - nowS();
  if (gap < 60) return 'soon';
  if (gap < 3600) return 'in ${gap ~/ 60} min';
  if (gap < 86400) return 'in ${gap ~/ 3600} hr ${gap % 3600 ~/ 60} min';
  final days = gap ~/ 86400;
  return 'in $days ${days == 1 ? 'day' : 'days'}';
}

/// Plain words for a number that can run to six digits: `57,178`.
String manyText(int n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// The source a stored channel or title came from. Its id says so: `s12:l345`.
int? sourceOfItem(String id) => int.tryParse(RegExp(r'^s(\d+):').firstMatch(id)?[1] ?? '');

extension SourceData on Store {
  /// Like `sameSource`, and also finds a portal already added with this MAC
  /// address, which has to be read back from the keystore.
  Future<int?> sameSourceNow(SourceGuess g, {int? except}) async {
    final found = sameSource(g, except: except);
    if (found != null || g.kind != GuessKind.portal) return found;
    for (final r in sql("SELECT id FROM source WHERE type = 'portal' AND host = ?", [g.host])) {
      final id = r['id'] as int;
      if (id != except && await readSecret('source-$id') == g.password) return id;
    }
    return null;
  }

  void setSourceLook(int id, {required String name, String? color, String? icon}) {
    final clean = name.trim();
    db.execute('UPDATE source SET name = CASE WHEN ? = \'\' THEN name ELSE ? END, color = ?, icon = ? WHERE id = ?', [clean, clean, color, icon, id]);
    changed();
  }

  /// Every source's color. Rows of a long list each ask, so one read is kept
  /// until the data moves.
  Map<int, String> sourceColors() => sourceMarkCache ??= {for (final r in sql('SELECT id, color FROM source WHERE color IS NOT NULL')) r['id'] as int: r['color'] as String};

  String? sourceMark(int id) => sourceColors()[id];

  /// What a saved sign-in looks like, for putting back in the edit form.
  /// The password and MAC address are never read back.
  SourceGuess currentSignIn(Row0 r) => switch (r['type']) {
    'xtream' => SourceGuess(GuessKind.account, host: r['host'] as String?, username: r['username'] as String?),
    'portal' => SourceGuess(GuessKind.portal, host: r['host'] as String?),
    'tuner' => SourceGuess(GuessKind.tuner, host: r['host'] as String?),
    'file' => SourceGuess(GuessKind.file, url: r['url'] as String?),
    _ => SourceGuess(GuessKind.playlist, url: r['url'] as String?),
  };

  /// [g] with the saved password or MAC address, if the form left it blank.
  Future<SourceGuess> withSavedSecret(int id, SourceGuess g) async {
    if ((g.password ?? '').isNotEmpty || (g.kind != GuessKind.account && g.kind != GuessKind.portal)) return g;
    return SourceGuess(g.kind, host: g.host, username: g.username, password: await readSecret('source-$id'));
  }

  /// Changes where a source signs in, in place. Its channels are found by their
  /// ids on the provider, so stars and history stay when the same account moves
  /// server. [g] has passed its check. The refresh carries on in the background.
  Future<String?> changeSignIn(int id, SourceGuess g, SourceCheck c) async {
    db.execute('UPDATE source SET host = ?, username = ?, url = ?, expires_at = COALESCE(?, expires_at), last_error = NULL WHERE id = ?', [g.host, g.username, g.url, c.expiresAt, id]);
    dropPortalSession(id);
    if ((g.password ?? '').isNotEmpty) await setSourceSecret(id, g.password!);
    changed();
    return refresh(id);
  }

  /// Just the names, for a screen that redraws often.
  List<Row0> sourceNames() => sql('SELECT id, name FROM source ORDER BY id');

  List<Row0> guideLinks(int sourceId) => sql('SELECT * FROM source_guide WHERE source_id = ? ORDER BY id', [sourceId]);

  /// Saves a guide that passed its check and fetches it, if nothing else is loading.
  Future<String?> addGuide(int sourceId, String target) async {
    db.execute('INSERT OR IGNORE INTO source_guide (source_id, url) VALUES (?, ?)', [sourceId, target]);
    changed();
    return stage == null ? refreshGuide(sourceId) : null;
  }

  Future<String?> changeGuide(int guideRow, String target) async {
    final sourceId = sql('SELECT source_id FROM source_guide WHERE id = ?', [guideRow]).first['source_id'] as int;
    db.execute('UPDATE OR IGNORE source_guide SET url = ?, synced_at = NULL, programmes = NULL, last_error = NULL WHERE id = ?', [target, guideRow]);
    changed();
    return stage == null ? refreshGuide(sourceId) : null;
  }

  void removeGuide(int guideRow) {
    db.execute('DELETE FROM source_guide WHERE id = ?', [guideRow]);
    changed();
  }

  void setGuideHours(int id, int hours) {
    db.execute('UPDATE source SET guide_hours = ? WHERE id = ?', [hours, id]);
    changed();
  }

  /// Whether a refresh also fetches the guide the source itself names.
  void setGuideOwn(int id, bool on) {
    db.execute('UPDATE source SET guide_own = ? WHERE id = ?', [on ? 1 : 0, id]);
    changed();
  }

  /// One source's share of Guide coverage, cheap enough to draw on a settings page.
  Map<String, int> sourceGuideStats(int id) {
    final r = sql("SELECT count(*) AS channels, count(guide_how) AS linked FROM item WHERE source_id = ? AND kind = 'live' AND hidden = 0", [id]).first;
    return {'channels': r['channels'] as int, 'linked': r['linked'] as int};
  }

  /// How many channels and groups of one kind are showing, for Choose groups.
  Map<String, int> groupTotals(int id, String kind) {
    final r = sql(
      'SELECT count(*) AS groups, COALESCE(sum(hidden = 0), 0) AS shown_groups, COALESCE(sum(n), 0) AS channels, COALESCE(sum(CASE WHEN hidden = 0 THEN n ELSE 0 END), 0) AS shown '
      'FROM (SELECT c.hidden, count(i.id) AS n FROM category c LEFT JOIN item i ON i.kind = c.kind AND i.category_id = c.id WHERE c.source_id = ? AND c.kind = ? GROUP BY c.id)',
      [id, kind],
    ).first;
    return {for (final e in r.entries) e.key: e.value as int};
  }
}

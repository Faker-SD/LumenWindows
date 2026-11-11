import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../db.dart';
import '../knobs.dart';
import '../sources/failure.dart';
import '../sources/portal_client.dart';
import '../sources/private_address.dart';
import '../sources/tuner_client.dart';
import '../sources/xtream_client.dart';
import '../net/live_proxy.dart' show markLiveHost;
import '../store.dart';
import 'key_data.dart';

export '../sources/private_address.dart' show looksPrivateAddress, privateAddressHelp;

/// Keep in step with `version` in pubspec.yaml. A test checks it.
const vesperVersion = '1.0.3';

/// Absent or anything but '0' means score requests stay on.
const sportsEnabledPref = 'sports_enabled';

enum GuessKind { empty, account, playlist, server, file, portal, tuner, unknown }

/// What a pasted line turned out to be. An account link is split into its
/// parts here, so the password can go to the keystore and the link is dropped.
/// A portal, never guessed from a paste, keeps its MAC address in [password].
class SourceGuess {
  const SourceGuess(this.kind, {this.url, this.host, this.username, this.password, this.problem});
  final GuessKind kind;
  final String? url;
  final String? host;
  final String? username;
  final String? password;
  final String? problem;

  SourceGuess withLogin(String user, String pass) => SourceGuess(GuessKind.account, host: host, username: user.trim(), password: pass);
  String get hostName => Uri.tryParse(host ?? url ?? '')?.host ?? '';
}

const _userParams = ['username', 'user', 'uname'];
const _passParams = ['password', 'pass', 'passwd', 'pwd'];
const _accountPages = {'get.php', 'player_api.php', 'xmltv.php', 'panel_api.php'};

bool _looksLikeFilePath(String t) => RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(t) || t.startsWith(r'\\') || t.startsWith('/') || RegExp(r'^[^\s/\\:]+\.(m3u8?|txt)$', caseSensitive: false).hasMatch(t);

String _serverBase(Uri u) {
  final parts = u.pathSegments.where((s) => s.isNotEmpty).toList();
  final keep = parts.isNotEmpty && _accountPages.contains(parts.last.toLowerCase()) ? parts.sublist(0, parts.length - 1) : const <String>[];
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: keep.isEmpty ? null : '/${keep.join('/')}').toString();
}

String? _firstParam(Map<String, String> params, List<String> names) {
  for (final n in names) {
    final v = params[n];
    if (v != null && v.isNotEmpty) return v;
  }
  return null;
}

bool _looksLikePortal(List<String> parts) {
  final path = parts.join('/').toLowerCase();
  return path == 'c' || path == 'portal.php' || path == 'stalker_portal' || path.endsWith('/c') || path.startsWith('stalker_portal/');
}

/// Reads anything pasted into the one box. A link holding a password never
/// comes back as a playlist, because a playlist link is stored as typed.
SourceGuess guessSource(String raw) {
  var text = raw.trim().split(RegExp(r'[\r\n]+')).first.trim();
  text = text.replaceAll(RegExp(r'''^["'<\s]+|["'>\s]+$'''), '').replaceAll('&amp;', '&');
  if (text.isEmpty) return const SourceGuess(GuessKind.empty);
  if (text.toLowerCase().startsWith('file:')) {
    final f = Uri.tryParse(text);
    return f == null ? const SourceGuess(GuessKind.unknown, problem: 'That file link could not be read.') : SourceGuess(GuessKind.file, url: f.toFilePath(windows: Platform.isWindows));
  }
  if (_looksLikeFilePath(text)) return SourceGuess(GuessKind.file, url: text);
  const notALink = SourceGuess(GuessKind.unknown, problem: 'That does not look like a link or a server address.');
  if (text.contains(' ')) return notALink;
  final hasScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text);
  final u = Uri.tryParse(hasScheme ? text : 'http://$text');
  if (u == null) return notALink;
  if (u.scheme != 'http' && u.scheme != 'https') return const SourceGuess(GuessKind.unknown, problem: 'Vesper needs a link that starts with http or https.');
  final realHost = u.host == 'localhost' || u.host.contains('.') || u.host.contains(':') || u.hasPort;
  if (!realHost) return notALink;

  final params = {for (final e in u.queryParameters.entries) e.key.toLowerCase(): e.value};
  final info = u.userInfo.split(':');
  final user = _firstParam(params, _userParams) ?? (info.first.isEmpty ? null : Uri.decodeComponent(info.first));
  final pass = _firstParam(params, _passParams) ?? (info.length > 1 && info[1].isNotEmpty ? Uri.decodeComponent(info[1]) : null);
  if (pass != null) {
    if (user != null) return SourceGuess(GuessKind.account, host: _serverBase(u), username: user, password: pass);
    return const SourceGuess(GuessKind.unknown, problem: 'This link has a password but no username. Paste your server address and enter your login instead, so the password stays out of the database.');
  }
  final parts = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (_looksLikePortal(parts)) return const SourceGuess(GuessKind.unknown, problem: 'That looks like a portal address. Add it under MAC portal, with its MAC address.');
  if (parts.isEmpty || (parts.length == 1 && _accountPages.contains(parts.first.toLowerCase()))) return SourceGuess(GuessKind.server, host: _serverBase(u));
  return SourceGuess(GuessKind.playlist, url: u.toString());
}

/// The result of checking a source, with plain wording for the screen.
class SourceCheck {
  const SourceCheck(this.ok, this.message, {this.expiresAt, this.maxStreams, this.name});
  final bool ok;
  final String message;
  final int? expiresAt;
  final int? maxStreams;

  /// What the source calls itself, when it says.
  final String? name;
}

/// Turns an error into something to show a person. Network errors quote the
/// URL they failed on, and an Xtream URL carries the password, so raw error
/// text is never passed through.
String plainErrorText(String? raw) {
  final text = (raw ?? '').trim();
  if (text == privateAddressHelp || isWordedFailure(text) || RegExp(r'^The provider answered \d{3}\.$').hasMatch(text)) return text;
  return networkProblem(text);
}

/// A failure text [raw], or the private network note in its place when nothing
/// answered at [address] and that address looks private. A private address that
/// answers never reaches here. The result never quotes the address.
String reachText(String raw, String? address) => noAnswerTexts.contains(plainErrorText(raw)) && looksPrivateAddress(address) ? privateAddressHelp : raw;

String plainError(Object e, {String? address}) {
  final text = plainErrorText(e is XtreamAuthFailure || e is XtreamRequestFailure || e is SourceFailure ? e.toString() : '${e.runtimeType}: $e');
  return reachText(text, address);
}

const _waitLimit = Duration(seconds: 20);

Future<SourceCheck> checkAccount(String host, String user, String password, {http.Client? client}) async {
  markLiveHost(host);
  final c = XtreamClient(base: host, user: user, password: password, client: client);
  try {
    final info = await c.login().timeout(_waitLimit);
    final u = (info['user_info'] as Map?) ?? const {};
    final exp = int.tryParse('${u['exp_date']}');
    final expiresAt = exp == null || exp <= 0 ? null : exp;
    final max = int.tryParse('${u['max_connections']}');
    final maxStreams = max == null || max <= 0 ? null : max;
    final status = '${u['status'] ?? ''}'.toLowerCase();
    if (expiresAt != null && expiresAt < nowS()) return SourceCheck(false, 'This account expired on ${dayText(expiresAt)}.', expiresAt: expiresAt, maxStreams: maxStreams);
    if (status.isNotEmpty && status != 'active' && status != 'null') return SourceCheck(false, accountStateText(status), expiresAt: expiresAt, maxStreams: maxStreams);
    return SourceCheck(true, maxStreams == null ? 'Connected.' : 'Connected. Your plan allows $maxStreams at once.', expiresAt: expiresAt, maxStreams: maxStreams);
  } catch (e) {
    return SourceCheck(false, plainError(e, address: host));
  } finally {
    c.close();
  }
}

/// Signs in and asks for the genre list, the first thing a set-top box does.
Future<SourceCheck> checkPortal(String address, String mac, {http.Client? client}) async {
  markLiveHost(address);
  final c = PortalClient(address: address, mac: mac, client: client);
  try {
    final profile = await c.signIn().timeout(_waitLimit);
    await c.genres().timeout(_waitLimit);
    final at = profile.expiresAt;
    if (at != null && at < nowS()) return SourceCheck(false, 'This account expired on ${dayText(at)}.', expiresAt: at);
    return SourceCheck(true, 'Connected.', expiresAt: at);
  } catch (e) {
    return SourceCheck(false, plainError(e, address: address));
  } finally {
    c.close();
  }
}

Future<SourceCheck> checkTuner(String address, {http.Client? client}) async {
  final c = TunerClient(address: address, client: client);
  try {
    final info = await c.discover().timeout(_waitLimit);
    final lineup = await c.lineup().timeout(_waitLimit);
    if (lineup.isEmpty) return const SourceCheck(false, tunerEmpty);
    return SourceCheck(true, 'Found ${info.name} with ${lineup.length} channels.', maxStreams: info.tuners, name: info.name);
  } catch (e) {
    return SourceCheck(false, plainError(e, address: address));
  } finally {
    c.close();
  }
}

SourceCheck _judgePlaylist(List<int> head) {
  final text = utf8.decode(head, allowMalformed: true);
  final up = text.toUpperCase();
  if (text.trim().isEmpty) return const SourceCheck(false, 'That playlist is empty.');
  if (up.contains('#EXTM3U') || up.contains('#EXTINF')) return const SourceCheck(true, 'Playlist found.');
  if (up.contains('<HTML') || up.contains('<!DOCTYPE')) return const SourceCheck(false, 'That link opens a web page, not a playlist.');
  return const SourceCheck(false, 'That does not look like an M3U playlist.');
}

/// Reads only the first few kilobytes: enough to tell a playlist from an error page.
Future<SourceCheck> checkPlaylist(String url, {http.Client? client}) async {
  markLiveHost(url);
  final c = client ?? http.Client();
  try {
    final res = await c.send(http.Request('GET', Uri.parse(url))..headers.addAll(agentHeaders())).timeout(_waitLimit);
    if (res.statusCode != 200) return SourceCheck(false, replyProblem(res.statusCode, headers: res.headers, login: false));
    final head = <int>[];
    await () async {
      await for (final chunk in res.stream) {
        head.addAll(chunk);
        if (head.length >= 4096) break;
      }
    }().timeout(_waitLimit);
    return _judgePlaylist(head);
  } catch (e) {
    return SourceCheck(false, plainError(e, address: url));
  } finally {
    c.close();
  }
}

Future<SourceCheck> checkFile(String path) async {
  try {
    final f = File(path);
    if (!await f.exists()) return const SourceCheck(false, 'No file was found at that path.');
    return _judgePlaylist(await f.openRead(0, 4096).expand((b) => b).toList());
  } catch (e) {
    return SourceCheck(false, plainError(e));
  }
}

Future<SourceCheck> checkGuess(SourceGuess g, {http.Client? client}) => switch (g.kind) {
  GuessKind.account => checkAccount(g.host!, g.username!, g.password!, client: client),
  GuessKind.playlist => checkPlaylist(g.url!, client: client),
  GuessKind.file => checkFile(g.url!),
  GuessKind.portal => checkPortal(g.host!, g.password!, client: client),
  GuessKind.tuner => checkTuner(g.host!, client: client),
  _ => Future.value(SourceCheck(false, g.problem ?? 'Paste a link or a server address first.')),
};

enum HistoryPart { channels, movies, episodes, all }

// Item ids record what they are: s<source>:l live, :m movie, :t show or episode.
const _historyMatch = {
  HistoryPart.channels: "item_id GLOB 's[0-9]*:l*'",
  HistoryPart.movies: "item_id GLOB 's[0-9]*:m*'",
  HistoryPart.episodes: "item_id GLOB 's[0-9]*:t*'",
  HistoryPart.all: '1 = 1',
};

/// Runs on its own isolate with its own connection: both steps can take seconds.
Future<void> _compactGuide(String path) => Isolate.run(() {
  final db = openDb(path, profile: false);
  try {
    db.execute('DELETE FROM listing');
    db.execute('DELETE FROM guide_name');
    db.execute('DELETE FROM guide_hint');
    db.execute("DELETE FROM find WHERE kind = 'show'");
    db.execute('VACUUM');
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
  } finally {
    db.close();
  }
});

/// Source pages, history and storage for the Settings screens.
extension SettingsData on Store {
  bool get sportsEnabled => pref(sportsEnabledPref) != '0';

  List<Row0> sourceList() => sql("SELECT s.*, (SELECT count(*) FROM item i WHERE i.source_id = s.id AND i.kind = 'live') AS channels FROM source s ORDER BY s.id");
  Row0? sourceRow(int id) => sql('SELECT * FROM source WHERE id = ?', [id]).firstOrNull;

  Map<String, int> sourceCounts(int id) => {
    for (final r in sql('SELECT kind, count(*) n FROM item WHERE source_id = ? GROUP BY kind', [id])) r['kind'] as String: r['n'] as int,
  };

  void renameSource(int id, String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    db.execute('UPDATE source SET name = ? WHERE id = ?', [clean, id]);
    changed();
  }

  void setRefreshHours(int id, int hours) {
    db.execute('UPDATE source SET refresh_hours = ? WHERE id = ?', [hours, id]);
    changed();
  }

  void setStreamLimit(int id, int? limit) {
    db.execute('UPDATE source SET stream_limit = ? WHERE id = ?', [limit != null && limit > 0 ? limit : null, id]);
    changed();
  }

  /// The id of a source already added for this account or link.
  /// A portal's MAC address is in the keystore, so `sameSourceNow` covers those.
  int? sameSource(SourceGuess g, {int? except}) => switch (g.kind) {
    GuessKind.account => sql('SELECT id FROM source WHERE host = ? AND username = ?', [g.host, g.username]),
    GuessKind.tuner => sql("SELECT id FROM source WHERE type = 'tuner' AND host = ?", [g.host]),
    GuessKind.portal => const <Row0>[],
    _ => sql('SELECT id FROM source WHERE url = ?', [g.url]),
  }.map((r) => r['id'] as int).where((id) => id != except).firstOrNull;

  /// Saves a source that passed its check. The import carries on in the
  /// background, and the returned future finishes with it.
  Future<String?> addChecked(SourceGuess g, SourceCheck c, {List<String> guides = const [], String? name}) {
    // Each add method inserts its row before its first await.
    final done = switch (g.kind) {
      GuessKind.account => addXtream(g.host!, g.username!, g.password!, guides: guides),
      GuessKind.portal => addPortal(g.host!, g.password!, guides: guides),
      GuessKind.tuner => addTuner(g.host!, c.name ?? 'Antenna tuner', guides: guides),
      _ => addPlaylist(g.url!, guides: guides),
    };
    final id = sql('SELECT max(id) AS id FROM source').first['id'] as int;
    db.execute('UPDATE source SET expires_at = ?, stream_limit = ? WHERE id = ?', [c.expiresAt, c.maxStreams, id]);
    if (g.kind == GuessKind.file) db.execute('UPDATE source SET name = ? WHERE id = ?', [p.basenameWithoutExtension(g.url!.replaceAll(r'\', '/')), id]);
    if (name != null && name.trim().isNotEmpty) renameSource(id, name);
    changed();
    return done;
  }

  /// Checks a saved source and keeps what the provider reports. A stream limit
  /// the user set stays; only an empty one is filled in.
  Future<SourceCheck> checkSource(int id, {String? password, http.Client? client}) async {
    final r = sourceRow(id);
    if (r == null) return const SourceCheck(false, 'This source has been removed.');
    final type = r['type'];
    if (type == 'tuner') return checkTuner(r['host'] as String, client: client);
    if (type == 'm3u' || type == 'file') return type == 'file' ? checkFile(r['url'] as String) : checkPlaylist(r['url'] as String, client: client);
    final secret = password ?? await const FlutterSecureStorage().read(key: 'source-$id');
    if (secret == null || secret.isEmpty) return SourceCheck(false, type == 'portal' ? 'Vesper no longer has the MAC address for this portal. Use Edit sign-in to enter it again.' : 'Vesper no longer has the password for this account. Use Edit sign-in to enter it again.');
    final c = type == 'portal' ? await checkPortal(r['host'] as String, secret, client: client) : await checkAccount(r['host'] as String, r['username'] as String, secret, client: client);
    if (c.expiresAt != null || c.maxStreams != null) {
      db.execute('UPDATE source SET expires_at = COALESCE(?, expires_at), stream_limit = COALESCE(stream_limit, ?) WHERE id = ?', [c.expiresAt, c.maxStreams, id]);
      changed();
    }
    return c;
  }

  /// Removes a source and what points at it. Source ids get reused, so a star
  /// left behind could later land on a different account's channel.
  Future<void> forgetSource(int id) async {
    // Every profile, not only the open one: the id could return for any of them.
    eachProfile(db, dbPath, (schema) {
      for (final table in ['star', 'watched', 'resume', 'feed_vote', 'my_group_item']) {
        db.execute('DELETE FROM $schema.$table WHERE item_id LIKE ?', ['s$id:%']);
      }
    });
    db.execute('DELETE FROM title_info WHERE item_id LIKE ?', ['s$id:%']);
    await removeSource(id);
  }

  List<Row0> sourceGroups(int id, String kind) => sql(
    'SELECT c.id, c.name, c.hidden, count(i.id) AS n FROM category c LEFT JOIN item i ON i.kind = c.kind AND i.category_id = c.id WHERE c.source_id = ? AND c.kind = ? GROUP BY c.id ORDER BY c.pos',
    [id, kind],
  );

  void setGroupHidden(int groupId, bool hidden) {
    db.execute('UPDATE category SET hidden = ? WHERE id = ?', [hidden ? 1 : 0, groupId]);
    changed();
  }

  void setAllGroupsHidden(int sourceId, String kind, bool hidden) {
    db.execute('UPDATE category SET hidden = ? WHERE source_id = ? AND kind = ?', [hidden ? 1 : 0, sourceId, kind]);
    changed();
  }

  /// Refreshes each source whose interval has passed. Zero hours means by hand.
  /// A guide on its own interval reloads between full refreshes.
  Future<void> refreshDue() async {
    if (stage != null || playersOpen > 0) return;
    bool due(int? hours, int? at) => (hours ?? 0) > 0 && nowS() - (at ?? 0) >= hours! * 3600;
    for (final r in sql('SELECT id, refresh_hours, synced_at, guide_hours, guide_at FROM source')) {
      final id = r['id'] as int;
      if (sourceRow(id) == null) continue;
      if (due(r['refresh_hours'] as int?, r['synced_at'] as int?)) {
        await refresh(id);
      } else if (due(r['guide_hours'] as int?, r['guide_at'] as int?)) {
        await refreshGuide(id);
      }
    }
  }

  Map<HistoryPart, int> historyCounts() => {
    for (final e in _historyMatch.entries)
      e.key: sql('SELECT (SELECT count(*) FROM watched WHERE ${e.value}) + (SELECT count(*) FROM resume WHERE ${e.value} AND item_id NOT IN (SELECT item_id FROM watched)) AS n').first['n'] as int,
  };

  void clearHistory(HistoryPart part) {
    db.execute('DELETE FROM watched WHERE ${_historyMatch[part]}');
    db.execute('DELETE FROM resume WHERE ${_historyMatch[part]}');
    changed();
  }

  int get databaseBytes {
    final main = ['', '-wal', '-shm'].fold(0, (sum, end) {
      final f = File('$dbPath$end');
      return sum + (f.existsSync() ? f.lengthSync() : 0);
    });
    final people = Directory(p.join(p.dirname(dbPath), 'profiles'));
    return !people.existsSync() ? main : people.listSync().whereType<File>().fold(main, (sum, f) => sum + f.lengthSync());
  }

  /// Clears the guide and shrinks the file. Sources, stars and history stay.
  Future<void> clearGuideData() async {
    await _compactGuide(dbPath);
    changed();
  }

  Map<String, int> guideStats() {
    final r = sql("SELECT count(*) AS channels, count(guide_how) AS linked, sum(guide_how = 'manual') AS manual FROM item WHERE kind = 'live' AND hidden = 0").first;
    return {'channels': r['channels'] as int, 'linked': r['linked'] as int, 'manual': (r['manual'] as int?) ?? 0};
  }

  Map<String, int> libraryCounts() => {
    for (final r in sql('SELECT kind, count(*) n FROM item GROUP BY kind')) r['kind'] as String: r['n'] as int,
  };
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String dayText(int s) {
  final d = DateTime.fromMillisecondsSinceEpoch(s * 1000);
  return '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

String agoText(int s) {
  final gap = nowS() - s;
  if (gap < 60) return 'just now';
  if (gap < 3600) return '${gap ~/ 60} min ago';
  if (gap < 86400) return '${gap ~/ 3600} hr ago';
  final days = gap ~/ 86400;
  return days == 1 ? 'yesterday' : '$days days ago';
}

String expiryText(int at) {
  final days = (at - nowS()) / 86400;
  if (days < 0) return 'Expired on ${dayText(at)}';
  final n = days.ceil();
  return '${dayText(at)}, in $n ${n == 1 ? 'day' : 'days'}';
}

String sizeText(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class KeyHelp {
  const KeyHelp(this.keys, this.does, this.codes, {this.cmd});
  final String keys;
  final String does;

  /// Set when the key can be changed in Settings. A test holds [keys] and [does] to it.
  final Cmd? cmd;

  /// LogicalKeyboardKey names, space separated, so a test can check this list
  /// against the code.
  final String codes;
}

/// Every keyboard shortcut in the app. A test fails when code and list differ.
const shortcutGroups = <(String, List<KeyHelp>)>[
  ('Anywhere', [
    KeyHelp('Ctrl K, /', 'Search everything', 'keyK slash', cmd: Cmd.search),
    KeyHelp('F1, ?', 'Show this list', 'f1 question slash', cmd: Cmd.shortcuts),
    KeyHelp('Esc', 'Go back', 'escape', cmd: Cmd.back),
    KeyHelp('F', 'Full screen', 'keyF', cmd: Cmd.fullscreen),
    KeyHelp('Ctrl 1', 'Go to Home', 'digit1', cmd: Cmd.home),
    KeyHelp('Ctrl 2', 'Go to Live', 'digit2', cmd: Cmd.live),
    KeyHelp('Ctrl 3', 'Go to Guide', 'digit3', cmd: Cmd.guide),
    KeyHelp('Ctrl 4', 'Go to Sports', 'digit4', cmd: Cmd.sports),
    KeyHelp('Ctrl 5', 'Go to Movies', 'digit5', cmd: Cmd.movies),
    KeyHelp('Ctrl 6', 'Go to Series', 'digit6', cmd: Cmd.series),
    KeyHelp('Ctrl 7', 'Go to Movies & Shows', 'digit7', cmd: Cmd.watch),
    KeyHelp('Ctrl ,', 'Open Settings', 'comma', cmd: Cmd.settings),
    KeyHelp('Ctrl =, Ctrl Shift =', 'Larger interface', 'equal numpadAdd', cmd: Cmd.sizeUp),
    KeyHelp('Ctrl -, Ctrl Num -', 'Smaller interface', 'minus numpadSubtract', cmd: Cmd.sizeDown),
    KeyHelp('Ctrl 0, Ctrl Numpad 0', 'Reset interface size', 'digit0 numpad0', cmd: Cmd.sizeReset),
    KeyHelp('No key', 'Close Vesper', '', cmd: Cmd.quit),
  ]),
  ('On the Live screen', [
    KeyHelp('0 to 9', 'Type a channel number', 'digit0 numpad0'),
    KeyHelp('Enter', 'Go to that channel now', 'enter numpadEnter'),
    KeyHelp('Backspace', 'Remove the last digit', 'backspace'),
    KeyHelp('Esc', 'Cancel the number', 'escape'),
  ]),
  ('On the Multi screen', [
    KeyHelp('L', 'Next layout', 'keyL', cmd: Cmd.layout), KeyHelp('M', 'Fill Multi with the sound tile, or go back to the grid', 'keyM', cmd: Cmd.maximize),
    KeyHelp('Ctrl 1 to 9', 'Play sound from that tile', 'digit1 digit2 digit3 digit4 digit5 digit6 digit7 digit8 digit9'), KeyHelp('F', 'Full screen with only the tiles', 'keyF'), KeyHelp('Esc', 'Back to the grid, then out of full screen', 'escape'),
  ]),
  ('While watching', [
    KeyHelp('Space', 'Play or pause', 'space', cmd: Cmd.playPause),
    KeyHelp('Up, Page Up', 'Previous channel in the list', 'arrowUp pageUp', cmd: Cmd.channelUp),
    KeyHelp('Down, Page Down', 'Next channel in the list', 'arrowDown pageDown', cmd: Cmd.channelDown),
    KeyHelp('No key', 'First channel', '', cmd: Cmd.channelFirst),
    KeyHelp('No key', 'Last channel', '', cmd: Cmd.channelLast),
    KeyHelp('Backspace', 'Back to the channel you were just on', 'backspace', cmd: Cmd.previousChannel),
    KeyHelp('Left, J', 'Back 10 seconds', 'arrowLeft keyJ', cmd: Cmd.back10),
    KeyHelp('Right', 'Forward 10 seconds', 'arrowRight', cmd: Cmd.forward10),
    KeyHelp('Shift Left', 'Back 1 minute', 'arrowLeft', cmd: Cmd.back60),
    KeyHelp('Shift Right', 'Forward 1 minute', 'arrowRight', cmd: Cmd.forward60),
    KeyHelp('L', 'Back to live', 'keyL', cmd: Cmd.toLive),
    KeyHelp('P', 'Pop out', 'keyP', cmd: Cmd.popOut),
    KeyHelp('M', 'Mute or unmute', 'keyM', cmd: Cmd.mute),
    KeyHelp('No key', 'Volume up', '', cmd: Cmd.volumeUp),
    KeyHelp('No key', 'Volume down', '', cmd: Cmd.volumeDown),
    KeyHelp('G', 'Open channels and guide', 'keyG', cmd: Cmd.guidePanel),
    KeyHelp('O', 'Open the More menu', 'keyO', cmd: Cmd.more),
    KeyHelp('I', 'Show or hide stream stats', 'keyI', cmd: Cmd.stats),
    KeyHelp('C', 'Turn subtitles on or off', 'keyC', cmd: Cmd.subtitles),
    KeyHelp('No key', 'Next audio track', '', cmd: Cmd.nextAudio),
    KeyHelp('No key', 'Next picture shape', '', cmd: Cmd.aspect),
    KeyHelp('No key', 'Zoom in', '', cmd: Cmd.zoomIn),
    KeyHelp('No key', 'Zoom out', '', cmd: Cmd.zoomOut),
    KeyHelp('.', 'Next frame', 'period', cmd: Cmd.frameNext),
    KeyHelp(',', 'Previous frame', 'comma', cmd: Cmd.framePrevious),
    KeyHelp('R', 'Start or stop recording a live channel', 'keyR', cmd: Cmd.record),
    KeyHelp('Ctrl D', 'Star this channel', 'keyD', cmd: Cmd.star),
    KeyHelp('Esc', 'Close the open panel, or leave the player', 'escape', cmd: Cmd.closePlayer),
    KeyHelp('K', 'Play or pause, in Movies & Shows', 'keyK'),
    KeyHelp('Shift N', 'Next episode, in Movies & Shows', 'keyN'),
    KeyHelp('Shift P', 'Previous episode, in Movies & Shows', 'keyP'),
  ]),
  ('On the Guide screen', [
    KeyHelp('[', 'Previous day', 'bracketLeft', cmd: Cmd.dayBack),
    KeyHelp(']', 'Next day', 'bracketRight', cmd: Cmd.dayNext),
    KeyHelp('No key', 'Jump to now', '', cmd: Cmd.guideNow),
  ]),
  ('In channels and guide', [
    KeyHelp('Up', 'Move up a row', 'arrowUp'),
    KeyHelp('Down', 'Move down a row', 'arrowDown'),
    KeyHelp('Page Up', 'Move up eight rows', 'pageUp'),
    KeyHelp('Page Down', 'Move down eight rows', 'pageDown'),
    KeyHelp('Left', 'Previous tab', 'arrowLeft'),
    KeyHelp('Right', 'Next tab', 'arrowRight'),
    KeyHelp('Enter', 'Tune to the chosen channel', 'enter numpadEnter'),
    KeyHelp('G', 'Close', 'keyG'),
    KeyHelp('Esc', 'Close', 'escape'),
  ]),
  ('In the More menu', [
    KeyHelp('Up', 'Previous item', 'arrowUp'),
    KeyHelp('Down', 'Next item', 'arrowDown'),
    KeyHelp('Esc', 'Close', 'escape'),
  ]),
];

/// The same list for a remote, in the words printed on one. The same test holds
/// it to the code, and a remote has plenty of keys a keyboard does not.
const remoteGroups = <(String, List<KeyHelp>)>[
  ('Anywhere', [
    KeyHelp('Arrows', 'Move', 'arrowUp arrowDown arrowLeft arrowRight'),
    KeyHelp('OK', 'Press what is lit', 'select gameButtonA'),
    KeyHelp('Hold OK', 'Open the channel menu, or a note on screen', 'select'),
    KeyHelp('Menu', 'Open the channel menu', 'contextMenu'),
    KeyHelp('Back', 'Close, go back, then the side rail, then Home, then leave', 'goBack browserBack gameButtonB'),
    KeyHelp('Search', 'Search by voice', 'browserSearch'),
    KeyHelp('0 to 9', 'On Live, go to a channel number', 'digit0 numpad0'),
  ]),
  ('While watching', [
    KeyHelp('Up, Ch +', 'Next channel', 'arrowUp channelUp'),
    KeyHelp('Down, Ch -', 'Previous channel', 'arrowDown channelDown'),
    KeyHelp('Left, Rewind', 'Back 10 seconds. Hold to go faster', 'arrowLeft mediaRewind'),
    KeyHelp('Right, Forward', 'Forward 10 seconds. Hold to go faster', 'arrowRight mediaFastForward'),
    KeyHelp('OK', 'Show the controls', 'select'),
    KeyHelp('Back', 'Hide the controls, then leave', 'goBack'),
    KeyHelp('Play, Pause', 'Play or pause', 'mediaPlayPause mediaPlay mediaPause'),
    KeyHelp('Stop', 'Leave the player', 'mediaStop'),
    KeyHelp('Next, Previous', 'Change channel, or the next episode', 'mediaTrackNext mediaTrackPrevious'),
    KeyHelp('Guide', 'Open channels and guide', 'guide'),
    KeyHelp('Menu', 'Open the More menu', 'contextMenu'),
    KeyHelp('Info', 'Show or hide stream stats', 'info'),
    KeyHelp('0 to 9', 'Go to a channel number', 'digit0 numpad0'),
    KeyHelp('Last, Recall', 'Back to the channel you were just on', 'mediaLast'),
    KeyHelp('CC, Subtitles', 'Turn subtitles on or off', 'closedCaptionToggle'),
    KeyHelp('Audio', 'Next audio track', 'mediaAudioTrack'),
    KeyHelp('Record', 'Start or stop recording a live channel', 'mediaRecord'),
    KeyHelp('Zoom, Aspect', 'Next picture shape', 'zoomToggle'),
  ]),
];

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'sources/tmdb.dart' show tmdbBuiltInKey;

// A log is the one file a person may hand to someone else, so everything goes
// through `redact` on the way in, and again when a report reads it back.

final _links = RegExp(r'\b[a-z][a-z0-9+.\-]*://\S+', caseSensitive: false);
final _streamPaths = RegExp(r'/(live|movie|series|timeshift)/[^/\s]+/[^/\s]+/\S*', caseSensitive: false);
final _pairs = RegExp(r'\b(password|passwd|pwd|pass|username|user|uname|token|auth|api[_-]?key|key)\b(\s*[=:]\s*)\S+', caseSensitive: false);
final _ips = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b');
final _domains = RegExp(r'\b(?:[a-z0-9-]+\.)+([a-z]{2,})(?::\d+)?\b', caseSensitive: false);
final _homes = RegExp(r'([A-Za-z]:\\Users\\|/home/|/Users/)[^\\/\s]+');
const _fileEnds = {'dart', 'dll', 'exe', 'db', 'log', 'json', 'png', 'txt', 'so', 'cc', 'cpp', 'h', 'c'};

/// Takes out anything that points at a provider or a person: links, stream
/// paths, logins, addresses and any of [words], which are the hosts and names
/// Vesper already knows about.
String redact(String text, {Iterable<String> words = const []}) {
  var out = text;
  for (final w in words) {
    if (w.length > 2) out = out.replaceAll(RegExp(RegExp.escape(w), caseSensitive: false), '<hidden>');
  }
  out = out.replaceAll(_links, '<link>').replaceAll(_streamPaths, '<stream>');
  out = out.replaceAllMapped(_pairs, (m) => '${m[1]}${m[2]}<hidden>');
  out = out.replaceAll(_ips, '<address>');
  out = out.replaceAllMapped(_domains, (m) => _fileEnds.contains(m[1]!.toLowerCase()) ? m[0]! : '<address>');
  return out.replaceAllMapped(_homes, (m) => '${m[1]}<you>');
}

const logFile = 'vesper.log';
const logFileBytes = 1024 * 1024;
const logFilesKept = 3;
const _name = 'vesper';

/// The log on disk, written in the background and rotated by size, so it stays
/// small however long the app runs. Nothing here ever leaves the device.
class Vlog {
  Vlog({this.limit = logFileBytes});

  /// Bytes before the log rolls over.
  final int limit;
  String? _dir;
  bool detailed = false;
  final _words = <String>{};
  final _waiting = <String>[];
  Future<void> _tail = Future.value();

  String? get folder => _dir;

  void open(String dir) {
    _dir = dir;
    try {
      Directory(dir).createSync(recursive: true);
    } on FileSystemException {
      _dir = null;
    }
  }

  void close() => _dir = null;

  /// Words to take out of every line from now on, such as a provider's host.
  void hide(Iterable<String?> words) => _words.addAll(words.whereType<String>().where((w) => w.length > 2));

  String clean(String text) => redact(text, words: _words);

  void info(String area, String text) => _add(area, text);

  final _lastSaid = <String, DateTime>{};

  /// [info], at most once every [every] for the same [area] and [text], for
  /// something that can go wrong on every tick of a timer.
  void now(String area, String text, {Duration every = const Duration(minutes: 10)}) {
    final at = DateTime.now();
    final last = _lastSaid['$area $text'];
    if (last != null && at.difference(last) < every) return;
    _lastSaid['$area $text'] = at;
    _add(area, text);
  }

  /// Only with Detailed logging on. Player messages quote URLs, so they rely on [redact].
  void detail(String area, String text) {
    if (detailed) _add(area, text);
  }

  /// Areas also written to Android's own log, where `adb logcat -s flutter`
  /// reads them from a PC: how a TV box plays sound and picture (2026-11-11).
  /// Cleaned the same way, so no link or host is in them (rule 3).
  static const _alsoAndroid = {'sound', 'picture'};

  void _add(String area, String text) {
    if (Platform.isAndroid && _alsoAndroid.contains(area)) {
      // ignore: avoid_print
      print('vesper $area: ${clean(text).replaceAll(RegExp(r'[\r\n]+'), ' ')}');
    }
    if (_dir == null) return;
    final line = clean(text).replaceAll(RegExp(r'[\r\n]+'), ' ');
    _waiting.add('${DateTime.now().toIso8601String()} $area: $line\n');
    if (_waiting.length == 1) _tail = _tail.then((_) => _drain());
  }

  Future<void> _drain() async {
    final dir = _dir;
    if (dir == null || _waiting.isEmpty) return _waiting.clear();
    final text = _waiting.join();
    _waiting.clear();
    try {
      final f = File(p.join(dir, logFile));
      await f.writeAsString(text, mode: FileMode.append, flush: true);
      if (await f.length() >= limit) await _rotate(dir);
    } on FileSystemException {
      // A log must never stop anything else.
    }
  }

  Future<void> _rotate(String dir) async {
    File old(int n) => File(p.join(dir, '$_name.$n.log'));
    if (await old(logFilesKept).exists()) await old(logFilesKept).delete();
    for (var n = logFilesKept - 1; n >= 1; n--) {
      if (await old(n).exists()) await old(n).rename(old(n + 1).path);
    }
    await File(p.join(dir, logFile)).rename(old(1).path);
  }

  /// Waits until what was logged so far is on disk.
  Future<void> flush() async {
    await _tail;
    if (_waiting.isNotEmpty) await _drain();
  }

  Future<List<File>> files() async {
    final dir = _dir;
    if (dir == null || !await Directory(dir).exists()) return const [];
    return (await Directory(dir).list().toList()).whereType<File>().where((f) => f.path.endsWith('.log')).toList();
  }

  Future<int> bytes() async {
    var sum = 0;
    for (final f in await files()) {
      sum += await f.length();
    }
    return sum;
  }

  /// Empties the log in use and deletes the ones before it.
  Future<void> clear() async {
    await flush();
    for (final f in await files()) {
      if (p.basename(f.path) != logFile) await f.delete();
    }
    final now = _dir == null ? null : File(p.join(_dir!, logFile));
    if (now != null && await now.exists()) await now.writeAsString('');
  }

  static const _sent = ' report: sent up to ';

  /// A report made at [at] was sent: the next one starts after it (the owner, 2026-12-26). The log itself stays, to
  /// look into later; a line in it says up to when.
  void reportSent(DateTime at) => _add('report', 'sent up to ${at.toIso8601String()}');

  /// The newest lines, oldest first, cleaned again on the way out. [unsent]: only those after the last report sent.
  Future<List<String>> recent({int lines = 300, bool unsent = false}) async {
    final all = await _recent(lines);
    if (!unsent) return all;
    final k = all.lastIndexWhere((l) => l.contains(_sent));
    if (k < 0) return all;
    final upTo = all[k].split(_sent).last.trim();
    return [for (final l in all) if (!l.contains(_sent) && l.split(' ').first.compareTo(upTo) > 0) l];
  }

  Future<List<String>> _recent(int lines) async {
    await flush();
    final dir = _dir;
    if (dir == null) return const [];
    final out = <String>[];
    for (final name in [logFile, for (var n = 1; n <= logFilesKept; n++) '$_name.$n.log']) {
      final f = File(p.join(dir, name));
      if (!await f.exists()) continue;
      out.insertAll(0, (await f.readAsLines()).map(clean));
      if (out.length >= lines) break;
    }
    return out.length <= lines ? out : out.sublist(out.length - lines);
  }
}

// The TMDB key built into Vesper is hidden from the very first line.
final vlog = Vlog()..hide([tmdbBuiltInKey]);

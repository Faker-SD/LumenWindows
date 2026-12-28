/// How well things play on this device (the owner, 2026-12-25): how long each source took to open, how often it
/// stopped to load, and whether it failed. Kept here, the last [PlayLog.most]; in a report only as sums and add-ons'
/// names, never what was watched nor any address. The same numbers put a server that keeps failing here after the
/// others. The phone and the PC share this file (`play_log.dart` in each); the TV's is `PlayLog.java`.
library;

import 'dart:math' show min;

/// One source tried: what kind of thing, whose it was, and how it went.
class PlayTry {
  PlayTry({required this.at, required this.kind, required this.addon, required this.server, this.openMs = -1, this.stops = 0, this.stoppedMs = 0});

  /// When, "film", "channel" or "event", the add-on's name, and its server as a number only.
  final int at;
  final String kind, addon, server;

  /// To its first picture, or -1: it never came.
  int openMs;
  int stops, stoppedMs;

  bool get failed => openMs < 0;

  String get line => [at, kind, addon.replaceAll(RegExp(r'[|\n]'), ' '), server, openMs, stops, stoppedMs].join('|');

  static PlayTry? of(String line) {
    final p = line.split('|');
    if (p.length != 7) return null;
    final n = [for (final k in const [0, 4, 5, 6]) int.tryParse(p[k])];
    if (n.contains(null)) return null;
    return PlayTry(at: n[0]!, kind: p[1], addon: p[2], server: p[3], openMs: n[1]!, stops: n[2]!, stoppedMs: n[3]!);
  }
}

class PlayLog {
  PlayLog({this.clock = _now});
  static final PlayLog i = PlayLog();
  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static const most = 80;

  /// Older than this says little of how a source does now.
  static const fresh = Duration(days: 14);

  /// So long to open is as good as failing.
  static const slowMs = 12000;

  final int Function() clock;

  /// Where the app keeps it: set as it starts.
  String Function() read = () => '';
  void Function(String) write = (_) {};

  PlayTry? _on;
  String _url = '';
  int _askedAt = 0, _stoppedAt = 0, _movedAt = 0;

  /// [url] is asked for. The same one asked again (a retry) goes on as the same try.
  void asked(String kind, String addon, String url) {
    if (_on != null && _url == url) return;
    left();
    _askedAt = clock();
    _on = PlayTry(at: _askedAt, kind: kind, addon: addon, server: server(url));
    _url = url;
    _stoppedAt = 0;
  }

  /// It plays: the first time, how long it took; after that, the end of a stop.
  void playing() {
    final t = _on;
    if (t == null) return;
    final now = clock();
    if (t.openMs < 0) {
      t.openMs = min(600000, now - _askedAt);
    } else if (_stoppedAt > 0) {
      t.stops++;
      t.stoppedMs += now - _stoppedAt;
    }
    _stoppedAt = 0;
  }

  /// Moved by hand: the load that follows isn't a stop.
  void moved() {
    _movedAt = clock();
    _stoppedAt = 0;
  }

  /// It stopped to load by itself.
  void loading() {
    final now = clock();
    if (_on == null || _on!.openMs < 0 || _stoppedAt > 0 || now - _movedAt < 3000) return;
    _stoppedAt = now;
  }

  /// This source given up on.
  void gaveUp() {
    final t = _on;
    if (t == null) return;
    if (t.openMs >= 0 && _stoppedAt > 0) playing();
    _on = null;
    _url = '';
    final all = _lines(read())..add(t.line);
    write(all.skip(all.length > most ? all.length - most : 0).join('\n'));
  }

  /// The player closed, or went on to another. Left before it opened, sooner than a person waits: says nothing.
  void left() {
    final t = _on;
    if (t == null) return;
    if (t.openMs < 0 && clock() - _askedAt < 10000) {
      _on = null;
      _url = '';
      return;
    }
    gaveUp();
  }

  /// Something is on, or being opened.
  bool get busy => _on != null;

  /// What's on right now, for the report sent from the player.
  String get nowText {
    final t = _on;
    if (t == null) return 'nothing asked for';
    final now = clock(), stops = t.stops + (_stoppedAt > 0 ? 1 : 0);
    return '${t.kind}${t.addon.isEmpty ? '' : ' from ${t.addon}'}'
        '${t.openMs < 0 ? ', not open after ${_secs(now - _askedAt)}' : ', opened in ${_secs(t.openMs)}'}'
        '${stops > 0 ? ', stopped to load $stops times' : ''}'
        '${_stoppedAt > 0 ? ', loading for ${_secs(now - _stoppedAt)}' : ''}';
  }

  List<PlayTry> get all => _lines(read()).map(PlayTry.of).nonNulls.toList();

  static List<String> _lines(String s) => [for (final l in s.split('\n')) if (l.isNotEmpty) l];

  /// A server's name as a number: the same one is known again, and it can't be read.
  static String server(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return '';
    var h = 0;
    for (final c in host.toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  /// Whether an add-on's server does badly here: of its last six tries in two weeks, three at least, half of them
  /// never opened or took as long as failing does.
  bool bad(List<PlayTry> all, String addon, String server) {
    final from = clock() - fresh.inMilliseconds;
    final l = all.reversed.where((t) => t.addon == addon && t.server == server && t.at >= from).take(6).toList();
    return l.length >= 3 && l.where((t) => t.failed || t.openMs >= slowMs).length * 2 >= l.length;
  }

  /// [list] without those from servers that do badly here; all of it when nothing else is left.
  List<T> good<T>(List<T> list, String Function(T) addon, String Function(T) url) {
    final log = all;
    if (log.length < 3 || list.length < 2) return list;
    final known = <String, bool>{};
    final out = list.where((x) {
      final a = addon(x), s = server(url(x));
      return !(known['$a\n$s'] ??= bad(log, a, s));
    }).toList();
    return out.isEmpty ? list : out;
  }

  /// [list] with those from servers that do badly here after the rest, each part in its own order.
  List<T> badLast<T>(List<T> list, String Function(T) addon, String Function(T) url) {
    final well = good(list, addon, url), had = {...well};
    return well.length == list.length ? list : [...well, ...list.where((x) => !had.contains(x))];
  }

  /// For the report: each kind's sums, then each add-on's. Empty with nothing played yet.
  String get summary {
    final from = clock() - fresh.inMilliseconds;
    final l = all.where((t) => t.at >= from).toList();
    final names = {for (final t in l) if (t.addon.isNotEmpty) t.addon}.toList()..sort();
    return [
      for (final k in const ['film', 'channel', 'event'])
        if (l.any((t) => t.kind == k)) _sums(k, l.where((t) => t.kind == k)),
      for (final a in names) '  ${_sums(a, l.where((t) => t.addon == a))}',
    ].join('\n');
  }

  static String _sums(String name, Iterable<PlayTry> l) {
    final open = [for (final t in l) if (!t.failed) t.openMs]..sort();
    final stops = l.fold(0, (n, t) => n + t.stops), ms = l.fold(0, (n, t) => n + t.stoppedMs);
    return '$name: ${l.length} tried, ${l.where((t) => t.failed).length} never opened'
        '${open.isEmpty ? '' : '; opened in ${_secs(open[open.length ~/ 2])} as a rule, ${_secs(open.last)} at worst'}'
        '${stops == 0 ? '' : '; ${l.where((t) => t.stops > 0).length} stopped to load, $stops times, ${_secs(ms ~/ stops)} each'}';
  }

  static String _secs(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';
}

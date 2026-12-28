/// A problem report sent by itself, from the owner's own account and nobody else's (his ask, 2026-12-28): an error of
/// Lumen's own, or something that didn't open or kept stopping. Never while something plays, the same problem once a
/// day, [AutoReport.most] reports a day. The phone and the PC share this file (`auto_report.dart` in each); the TV's is
/// `AutoReport.java`.
library;

import 'dart:convert';

import 'play_log.dart';

/// One thing that went wrong: what makes it the same as another, and what a report says of it.
typedef Wrong = ({String key, String said});

/// A failed try followed this soon by one of its kind that opened was only passed over.
const _passedOver = Duration(minutes: 3);

/// What went wrong with what was played since [from]: never what it was, only its kind and the add-on's name.
List<Wrong> playsWrong(List<PlayTry> all, int from) {
  final out = <String, ({int times, String said})>{};
  void add(String key, String said) => out[key] = (times: (out[key]?.times ?? 0) + 1, said: said);
  for (final (i, t) in all.indexed) {
    if (t.at < from) continue;
    final of = '${t.kind}${t.addon.isEmpty ? '' : ' from ${t.addon}'}';
    if (t.failed) {
      final other = all.skip(i + 1).any((o) => !o.failed && o.kind == t.kind && o.at - t.at <= _passedOver.inMilliseconds);
      if (!other) add('open|$of', '$of didn\'t open');
    } else if (t.stops >= 5 || t.stoppedMs >= 30000) {
      add('stops|$of', '$of stopped to load ${t.stops} times, ${(t.stoppedMs / 1000).toStringAsFixed(1)} s in all');
    }
  }
  return [for (final e in out.entries) (key: e.key, said: e.value.times > 1 ? '${e.value.said} (${e.value.times} like it)' : e.value.said)];
}

/// No internet, or a server that didn't answer: not an error of Lumen's own.
bool outsideError(String said) => _outside.hasMatch(said);
final _outside = RegExp(r'SocketException|HandshakeException|TlsException|TimeoutException|HttpException|ClientException|NetworkImage|HTTP request failed|Connection (?:closed|reset)');

class AutoReport {
  AutoReport({required this.read, required this.write, required this.allowed, required this.busy, required this.plays, required this.errors, required this.send, this.clock = DateTime.now});

  static const most = 4;

  /// Where the app keeps what was sent and when.
  final String Function() read;
  final void Function(String) write;

  /// The owner's account is signed in and this is on.
  final Future<bool> Function() allowed;

  /// Something plays, or just did.
  final bool Function() busy;
  final List<PlayTry> Function() plays;
  final Future<List<Wrong>> Function(DateTime from) errors;

  /// Sends the report whose title begins with the first and whose first part is the second.
  final Future<bool> Function(String title, String part) send;
  final DateTime Function() clock;

  bool _looking = false;
  DateTime? _notBefore;

  /// Everything up to now was told of, or isn't to be: only what comes after counts.
  void upToNow() => _keep(_state()..['from'] = clock().millisecondsSinceEpoch);

  Map<String, dynamic> _state() {
    try {
      final j = jsonDecode(read());
      if (j is Map<String, dynamic>) return j;
    } on FormatException {
      // nothing kept yet
    }
    return {};
  }

  void _keep(Map<String, dynamic> s) => write(jsonEncode(s));

  /// Looks for something new that went wrong, and sends it. True when a report went.
  Future<bool> look() async {
    if (_looking) return false;
    _looking = true;
    try {
      if (!await allowed()) return false;
      final now = clock(), s = _state(), from = s['from'];
      // the first time: what is from before stays where it is
      if (from is! int) {
        upToNow();
        return false;
      }
      if (busy() || (_notBefore?.isAfter(now) ?? false)) return false;
      final wrong = [...await errors(DateTime.fromMillisecondsSinceEpoch(from)), ...playsWrong(plays(), from)];
      if (wrong.isEmpty) return false;
      final day = '$now'.substring(0, 10), today = s['day'] == day;
      final told = {if (today) ...(s['told'] as List).cast<String>()};
      final sent = today ? s['sent'] as int : 0;
      final fresh = [for (final w in wrong) if (!told.contains(w.key)) w];
      Map<String, dynamic> state(int sent) => {'from': now.millisecondsSinceEpoch, 'day': day, 'sent': sent, 'told': [...told, for (final w in fresh) w.key]};
      if (fresh.isEmpty) {
        _keep(state(sent));
        return false;
      }
      // enough for today: these go tomorrow
      if (sent >= most) return false;
      final more = fresh.length - 1;
      final ok = await send('by itself: ${fresh.first.said}${more > 0 ? ', and $more more' : ''}', 'SENT BY ITSELF\n${[for (final w in fresh) w.said].join('\n')}');
      if (ok) {
        _keep(state(sent + 1));
      } else {
        _notBefore = now.add(const Duration(minutes: 30));
      }
      return ok;
    } finally {
      _looking = false;
    }
  }
}

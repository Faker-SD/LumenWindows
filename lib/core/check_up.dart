/// Check Lumen (the owner, 2026-12-25): the internet, the Lumen account, each Live TV list and each add-on asked once,
/// and what's wrong said in plain words, so it's plain whether it's the connection, a provider or Lumen. Only servers
/// Lumen already uses are asked; an address is never shown nor kept. The phone and the PC share this file
/// (`check_up.dart` in each); the TV's is `CheckUp.java`.
library;

import 'package:http/http.dart' as http;

enum CheckHow { ok, warn, bad }

enum CheckKind { net, account, list, addon }

class CheckLine {
  const CheckLine(this.how, this.kind, this.name, this.said);
  final CheckHow how;
  final CheckKind kind;
  final String name, said;
}

const checkOk = 'Working';

/// What it comes to, in one line.
String checkSum(List<CheckLine> all) {
  bool bad(CheckKind k) => all.any((l) => l.how == CheckHow.bad && l.kind == k);
  if (bad(CheckKind.net)) return 'It\'s your internet';
  if (bad(CheckKind.list)) return 'It\'s a Live TV list, not Lumen';
  if (bad(CheckKind.addon)) return 'It\'s an add-on, not Lumen';
  if (bad(CheckKind.account)) return 'It\'s the Lumen account';
  return 'Everything answers';
}

/// Everything in [ask] at once, [told] each answer in order as it comes. With no internet nothing else is asked: it
/// would all say the same.
Future<List<CheckLine>> checkAll({required Future<CheckLine> Function() net, required List<Future<CheckLine> Function()> ask, required void Function(CheckLine) told}) async {
  final first = await net();
  told(first);
  final out = [first];
  if (first.how == CheckHow.bad) return out;
  for (final f in [for (final a in ask) a().then<CheckLine?>((l) => l, onError: (_) => null)]) {
    final l = await f;
    if (l == null) continue;
    out.add(l);
    told(l);
  }
  return out;
}

/// Any answer at all from one of [urls] is internet.
Future<CheckLine> checkNet(List<String> urls, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    for (final u in urls) {
      final t = Stopwatch()..start();
      try {
        await c.get(Uri.parse(u)).timeout(const Duration(seconds: 8));
        return t.elapsed > const Duration(seconds: 4)
            ? const CheckLine(CheckHow.warn, CheckKind.net, 'Internet', 'Answers, but slowly')
            : const CheckLine(CheckHow.ok, CheckKind.net, 'Internet', checkOk);
      } catch (_) {
        // the next one
      }
    }
    return const CheckLine(CheckHow.bad, CheckKind.net, 'Internet', 'No connection. Check the Wi-Fi or the router');
  } finally {
    if (client == null) c.close();
  }
}

/// A server's answer about a list, in plain words; 0: it didn't answer.
CheckLine checkListCode(String name, int code) {
  if (code >= 200 && code < 400) return CheckLine(CheckHow.ok, CheckKind.list, name, checkOk);
  return CheckLine(
      CheckHow.bad,
      CheckKind.list,
      name,
      switch (code) {
        401 => 'Its user or password isn\'t taken',
        403 || 429 || 456 || 458 => 'The provider turned Lumen away',
        404 || 410 => 'The list isn\'t at that address any more',
        _ => 'The provider\'s server isn\'t answering',
      });
}

/// What an Xtream server says of the account itself ([info] is its `user_info`).
CheckLine checkXtream(String name, Object? info, DateTime now) {
  CheckLine line(CheckHow how, String said) => CheckLine(how, CheckKind.list, name, said);
  if (info is! Map) return checkListCode(name, 0);
  if ('${info['auth']}' == '0') return checkListCode(name, 401);
  final status = '${info['status'] ?? ''}'.toLowerCase();
  if (status == 'expired') return line(CheckHow.bad, 'The account has expired. Renew it with your provider');
  if (status.isNotEmpty && status != 'active') return line(CheckHow.bad, 'The provider has the account switched off');
  final exp = int.tryParse('${info['exp_date'] ?? ''}') ?? 0;
  if (exp > 0) {
    final left = DateTime.fromMillisecondsSinceEpoch(exp * 1000).difference(now);
    if (left < const Duration(days: 8)) return line(CheckHow.warn, 'Working. It ends in ${left.isNegative ? 0 : left.inDays} days');
  }
  final most = int.tryParse('${info['max_connections'] ?? ''}') ?? 0, on = int.tryParse('${info['active_cons'] ?? ''}') ?? 0;
  if (most > 0 && on >= most) return line(CheckHow.warn, 'Working, with $on of $most screens in use');
  return line(CheckHow.ok, checkOk);
}

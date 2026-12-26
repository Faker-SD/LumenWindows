import 'package:flutter/material.dart';

import '../core/addons/addon_client.dart' show AddonFailure;
import '../core/check_up.dart';
import '../core/data/addon_data.dart';
import '../core/data/addon_missed.dart';
import '../core/data/settings_data.dart';
import '../core/sources/failure.dart';
import '../core/store.dart';
import '../core/sync/vesper_account.dart';
import '../ui/look.dart';

/// Everything Check Lumen asks of [s]: the account, each TV source with its own sign-in, and each addon.
List<Future<CheckLine> Function()> checksOf(Store s) => [
  () async {
    const name = 'Lumen account';
    if (!s.syncReady || await s.accountSession() == null) return const CheckLine(CheckHow.warn, CheckKind.account, name, 'Not signed in');
    return await s.accountAnswers()
        ? const CheckLine(CheckHow.ok, CheckKind.account, name, checkOk)
        : const CheckLine(CheckHow.bad, CheckKind.account, name, 'Didn\'t answer, or needs signing in again');
  },
  for (final r in s.sql('SELECT id, name FROM source ORDER BY id'))
    () async {
      final c = await s.checkSource(r['id'] as int);
      return CheckLine(c.ok ? CheckHow.ok : CheckHow.bad, CheckKind.list, '${r['name']}', c.message);
    },
  for (final a in s.watchAddons(enabledOnly: true))
    () async {
      CheckLine bad(AddonProblem p) => CheckLine(CheckHow.bad, CheckKind.addon, a.manifest.name, addonFailure(p));
      try {
        final c = await s.addonClient(a.id);
        if (c == null) return bad(AddonProblem.notAddon);
        await c.manifest();
        return CheckLine(CheckHow.ok, CheckKind.addon, a.manifest.name, checkOk);
      } on AddonFailure catch (e) {
        return bad(e.problem);
      }
    },
  for (final m in s.missedAddons) () async => CheckLine(CheckHow.bad, CheckKind.addon, m.site, addonFailure(m.problem)),
];

/// Settings, Support, Check Lumen: what's failing, the internet, a TV source, an addon or the account.
class CheckLumenDialog extends StatefulWidget {
  const CheckLumenDialog({super.key, required this.net, required this.ask});
  final Future<CheckLine> Function() net;
  final List<Future<CheckLine> Function()> Function() ask;

  static Future<void> open(BuildContext context) {
    final s = context.storeOnce;
    return showDialog(
      context: context,
      builder: (_) => CheckLumenDialog(net: () => checkNet(['https://github.com/Faker-SD/lumen-tv', if (s.syncUrl.isNotEmpty) '${s.syncUrl}/auth/v1/health']), ask: () => checksOf(s)),
    );
  }

  @override
  State<CheckLumenDialog> createState() => _CheckLumenDialogState();
}

class _CheckLumenDialogState extends State<CheckLumenDialog> {
  final _lines = <CheckLine>[];
  bool _over = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _lines.clear();
      _over = false;
    });
    await checkAll(
      net: widget.net,
      ask: widget.ask(),
      told: (l) {
        if (mounted) setState(() => _lines.add(l));
      },
    );
    if (mounted) setState(() => _over = true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_over ? checkSum(_lines) : 'Checking…', style: ts(21, w: FontWeight.w600)),
    content: SizedBox(
      width: 560,
      height: 420,
      child: ListView(
        children: [
          for (final l in _lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    switch (l.how) {
                      CheckHow.ok => Icons.check_circle_rounded,
                      CheckHow.warn => Icons.error_outline_rounded,
                      CheckHow.bad => Icons.cancel_rounded,
                    },
                    size: 22,
                    color: switch (l.how) {
                      CheckHow.ok => Ink0.good,
                      CheckHow.warn => Colors.orangeAccent,
                      CheckHow.bad => Ink0.live,
                    },
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(l.name, style: ts(15.5, w: FontWeight.w600)), Text(l.said, style: ts(14, c: Ink0.dim))],
                    ),
                  ),
                ],
              ),
            ),
          if (!_over) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
        ],
      ),
    ),
    actions: [
      if (_over) Action0('Check again', onTap: _run),
      Action0('Close', main: true, onTap: () => Navigator.of(context).pop()),
    ],
  );
}

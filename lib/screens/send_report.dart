import 'dart:convert' show htmlEscape;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/data/upkeep_data.dart';
import '../core/data/settings_data.dart' show vesperVersion;
import '../core/log.dart';
import '../core/play_log.dart';
import '../core/play_watch.dart';
import '../core/report_issue.dart';
import '../core/sync/vesper_account.dart';
import '../ui/look.dart';
import 'highlights.dart' show openInBrowser;
import 'source_page.dart' show tell;

/// [report] (what `Store.problemReport` wrote) in two: its first lines, and its log, the newest line first.
(String, List<String>) _halves(String report) {
  final at = report.indexOf('\nRecent log\n');
  if (at < 0) return (report, const []);
  return (report.substring(0, at), report.substring(at + 12).split('\n').where((l) => l.trim().isNotEmpty).toList().reversed.toList());
}

/// The new issue's address for [report], as much of it as fits.
Uri reportToSend(String report, {required String version, String said = ''}) {
  final (about, log) = _halves(report);
  return reportIssue(app: 'PC', version: version, said: said, about: about, parts: log);
}

/// Opens [issue] in the person's browser. Windows hands on an address of about 2,000 letters at most and this is
/// longer, so it goes by a small page on this PC that leads there. The page holds the cleaned report and nothing more.
Future<void> openReport(Uri issue) async {
  final to = htmlEscape.convert('$issue');
  final f = File(p.join(Directory.systemTemp.path, 'lumen-send-report.html'));
  await f.writeAsString('<!doctype html><meta charset="utf-8"><title>Lumen</title><meta http-equiv="refresh" content="0;url=$to">'
      '<body style="font:18px sans-serif;background:#0b0b0d;color:#fff;padding:40px"><a style="color:#ff8a63" href="$to">Send the report on GitHub</a>');
  await openInBrowser(f.path);
}

/// "Didn't work" in the player (the owner, 2026-12-25): what was going on just now sent with the report, asked first,
/// as anyone can read it.
Future<void> didntWork(BuildContext context) async {
  final s = context.storeOnce;
  // read before the question: what was going on is what counts
  final now = PlayLog.i.nowText, more = PlayWatch.lines;
  final inNow = s.syncReady && await s.accountSession() != null;
  if (!context.mounted) return;
  if (!inNow) return tell(context, 'To send a report, sign in with your Lumen account, in Settings.');
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Didn\'t work?', style: ts(21, w: FontWeight.w600)),
      content: SizedBox(
        width: 460,
        child: Text('Send Lumen\'s developer what was happening just now? It says which addon, how it opened and what failed, never what you were watching. Anyone can read it on GitHub.', style: ts(15)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
        Action0('Send report', main: true, onTap: () => Navigator.of(c).pop(true)),
      ],
    ),
  );
  if (yes != true) return;
  final at = DateTime.now();
  final (about, log) = _halves(await s.problemReport());
  final w = reportWords(version: vesperVersion, said: 'didn\'t work, $now', about: about, parts: ['DIDN\'T WORK, just now\n${more.join('\n')}', ...log]);
  final ok = await s.sendReport(w.title, w.body);
  if (ok) vlog.reportSent(at);
  if (context.mounted) tell(context, ok ? 'Report sent. Thank you.' : 'It couldn\'t be sent. Try again in a while.');
}

/// What the dialog was closed with.
enum ReportDone { save, sent, signIn }

/// The report to read, what went wrong in the person's own words, and Send report, with the Lumen account: signed out,
/// it says so and leads to signing in (the owner, 2026-12-25). Null when it's closed.
class SendReportDialog extends StatefulWidget {
  const SendReportDialog(this.report, {super.key, required this.version, required this.signedIn, required this.canBrowse, required this.send, this.open = openReport});
  final String report;
  final String version;

  /// Signed in to a Lumen account, which is what sends it.
  final bool signedIn;

  /// A browser is there to open, the way round when the account's server doesn't take it.
  final bool canBrowse;
  final Future<bool> Function(String title, String body) send;
  final Future<void> Function(Uri) open;
  @override
  State<SendReportDialog> createState() => _SendReportDialogState();
}

class _SendReportDialogState extends State<SendReportDialog> {
  final _said = TextEditingController();
  bool _going = false, _failed = false;

  @override
  void dispose() {
    _said.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _going = true;
      _failed = false;
    });
    final (about, log) = _halves(widget.report);
    final w = reportWords(version: widget.version, said: _said.text, about: about, parts: log);
    final ok = await widget.send(w.title, w.body);
    if (!mounted) return;
    if (ok) return Navigator.of(context).pop(ReportDone.sent);
    setState(() {
      _going = false;
      _failed = true;
    });
  }

  Future<void> _github() async {
    try {
      await widget.open(reportToSend(widget.report, version: widget.version, said: _said.text));
      if (mounted) Navigator.of(context).pop();
    } on IOException {
      // no browser: Save to a file is still there
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Your problem report', style: ts(21, w: FontWeight.w600)),
    content: SizedBox(
      width: 640,
      height: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.signedIn) ...[
            TextField(controller: _said, minLines: 2, maxLines: 4, maxLength: 600, style: ts(14.5), decoration: const InputDecoration(hintText: 'What went wrong? What did you press?')),
            const SizedBox(height: 6),
            Text('It goes straight to Lumen\'s developer, and anyone can read it on GitHub. Sign-ins, addresses and channel names are taken out.', style: ts(14, c: Ink0.dim)),
          ] else
            Text('To send a report, sign in with your Lumen account.', style: ts(15.5, w: FontWeight.w600)),
          if (_failed)
            Row(children: [
              Expanded(child: Text('It couldn\'t be sent. Try again in a while.', style: ts(14))),
              if (widget.canBrowse) TextButton(onPressed: _github, child: const Text('Send it on GitHub instead')),
            ]),
          const SizedBox(height: 10),
          Expanded(
            child: Card0(
              color: Ink0.bg,
              pad: const EdgeInsets.all(12),
              child: SizedBox(width: double.infinity, child: SingleChildScrollView(child: SelectableText(widget.report, style: ts(12.5, c: Ink0.dim)))),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      Action0('Save to a file', onTap: () => Navigator.of(context).pop(ReportDone.save)),
      if (widget.signedIn)
        Action0(_going ? 'Sending…' : 'Send report', main: true, onTap: _going ? () {} : _send)
      else
        Action0('Sign in', main: true, onTap: () => Navigator.of(context).pop(ReportDone.signIn)),
    ],
  );
}

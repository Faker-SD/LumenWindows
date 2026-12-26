import 'dart:convert' show htmlEscape;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/report_issue.dart';
import '../ui/look.dart';
import 'highlights.dart' show openInBrowser;

/// The new issue's address for [report] (what `Store.problemReport` wrote): its first lines, then its log, the newest
/// line first, as much as fits.
Uri reportToSend(String report, {required String version, String said = ''}) {
  final at = report.indexOf('\nRecent log\n');
  final about = at < 0 ? report : report.substring(0, at);
  final log = at < 0 ? const <String>[] : report.substring(at + 12).split('\n').where((l) => l.trim().isNotEmpty).toList().reversed.toList();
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

/// The report to read, what went wrong in the person's own words, and Send report. Gives back whether to save it to a
/// file, or null when it's closed or sent.
class SendReportDialog extends StatefulWidget {
  const SendReportDialog(this.report, {super.key, required this.version, required this.canSend, this.open = openReport});
  final String report;
  final String version;

  /// A browser is there to open.
  final bool canSend;
  final Future<void> Function(Uri) open;
  @override
  State<SendReportDialog> createState() => _SendReportDialogState();
}

class _SendReportDialogState extends State<SendReportDialog> {
  final _said = TextEditingController();
  bool _failed = false;

  @override
  void dispose() {
    _said.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    try {
      await widget.open(reportToSend(widget.report, version: widget.version, said: _said.text));
      if (mounted) Navigator.of(context).pop();
    } on IOException {
      if (mounted) setState(() => _failed = true);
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
          if (widget.canSend) ...[
            TextField(controller: _said, minLines: 2, maxLines: 4, maxLength: 600, style: ts(14.5), decoration: const InputDecoration(hintText: 'What went wrong? What did you press?')),
            const SizedBox(height: 6),
            Text('Send report opens GitHub in your browser with this written: sign in, look it over and press Create. Anyone can read it there.', style: ts(14, c: Ink0.dim)),
          ] else
            Text('Nothing is sent: you decide what happens to the file.', style: ts(14, c: Ink0.dim)),
          const SizedBox(height: 4),
          Text('Sign-ins, addresses and channel names are taken out.', style: ts(14, c: Ink0.dim)),
          if (_failed) Text('The browser could not be opened. Save it to a file instead.', style: ts(14, c: Ink0.text)),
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
      Action0('Save to a file', main: !widget.canSend, onTap: () => Navigator.of(context).pop(true)),
      if (widget.canSend) Action0('Send report', main: true, onTap: _send),
    ],
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/upkeep_data.dart';
import 'package:vesper/core/report_issue.dart';
import 'package:vesper/screens/send_report.dart';
import 'package:vesper/ui/look.dart';

void main() {
  final report = buildReport(version: '3.79', system: 'Windows', sources: {'xtream': 1}, library: {'live': 3}, logLines: [
    for (var i = 0; i < 200; i++) '2026-12-25 player: line-$i ${i == 199 ? 'http://prov.example.test/live/joe/s3cret/1.ts' : 'opened in 300 ms'}',
  ]);

  test('the newest of the log goes, cleaned, and it fits', () {
    final u = reportToSend(report, version: '3.79', said: 'se congela');
    final body = u.queryParameters['body']!;
    expect(u.toString().length, lessThanOrEqualTo(reportMost));
    expect(body, allOf(startsWith('se congela'), contains('Lumen 3.79 on Windows'), contains('line-199 '), isNot(contains('line-3 '))));
    for (final s in ['prov', 'joe', 's3cret']) {
      expect(body, isNot(contains(s)));
    }
  });

  testWidgets('Send report opens it with the words written', (t) async {
    Uri? opened;
    await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: SendReportDialog(report, version: '3.79', canSend: true, open: (u) async => opened = u))));
    await t.enterText(find.byType(TextField), 'la guía no abre');
    await t.tap(find.text('Send report'));
    await t.pump();
    expect(opened!.queryParameters['title'], 'PC report: la guía no abre (Lumen 3.79)');
    expect(t.takeException(), isNull);
  });

  testWidgets('with no browser, only the file is offered', (t) async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: SendReportDialog(report, version: '3.79', canSend: false))));
    expect(find.text('Send report'), findsNothing);
    expect(find.text('Save to a file'), findsOneWidget);
  });
}

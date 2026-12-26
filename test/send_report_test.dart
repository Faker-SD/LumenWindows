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

  Widget app({required bool signedIn, required Future<bool> Function(String, String) send, void Function(Uri)? open}) => MaterialApp(
    theme: buildTheme(accentFrom(null)),
    home: Scaffold(body: SendReportDialog(report, version: '3.79', signedIn: signedIn, canBrowse: true, send: send, open: (u) async => open?.call(u))),
  );

  testWidgets('Send report sends it, whole and cleaned, with the words written', (t) async {
    (String, String)? sent;
    await t.pumpWidget(app(signedIn: true, send: (title, body) async {
      sent = (title, body);
      return true;
    }));
    await t.enterText(find.byType(TextField), 'la guía no abre');
    await t.tap(find.text('Send report'));
    await t.pump();
    expect(sent!.$1, 'la guía no abre (Lumen 3.79)');
    expect(sent!.$2, allOf(contains('line-199 '), contains('line-0 '), isNot(contains('s3cret'))));
    expect(t.takeException(), isNull);
  });

  testWidgets('not taken: it says so, and the browser is a way round', (t) async {
    Uri? opened;
    await t.pumpWidget(app(signedIn: true, send: (_, _) async => false, open: (u) => opened = u));
    await t.tap(find.text('Send report'));
    await t.pump();
    expect(find.textContaining('couldn\'t be sent'), findsOneWidget);
    await t.tap(find.text('Send it on GitHub instead'));
    await t.pump();
    expect(opened!.host, 'github.com');
  });

  testWidgets('signed out, it asks to sign in and sends nothing', (t) async {
    await t.pumpWidget(app(signedIn: false, send: (_, _) async => fail('sent')));
    expect(find.text('To send a report, sign in with your Lumen account.'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Send report'), findsNothing);
  });
}

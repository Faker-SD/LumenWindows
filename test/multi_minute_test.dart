import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/addon_multi_pick.dart';
import 'package:vesper/ui/look.dart';

import 'real_fonts.dart';

void main() {
  setUpAll(realFonts);

  testWidgets("adding a game to Multi shows each one's minute first", (t) async {
    final games = [
      {'id': '1', 'home': 'Brighton & Hove Albion', 'away': 'Wolverhampton Wanderers', 'league': 'Premier League', 'clock': "67'"},
      {'id': '2', 'home': 'Lakers', 'away': 'Warriors', 'league': 'NBA', 'clock': '3:12 - 4th'},
      {'id': '3', 'home': 'Celtic', 'away': 'Hearts', 'league': 'Scottish Premiership', 'clock': null},
    ];
    await t.pumpWidget(MaterialApp(theme: buildTheme(Colors.green), home: Builder(builder: (c) => TextButton(onPressed: () => pickLiveGame(c, games), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    for (final (clock, name) in [("67'", 'Brighton & Hove Albion v Wolverhampton Wanderers'), ('3:12 - 4th', 'Lakers v Warriors'), ('LIVE', 'Celtic v Hearts')]) {
      expect(t.getTopLeft(find.text(clock)).dx, lessThan(t.getTopLeft(find.text(name)).dx));
    }
    if (Platform.environment['SHOT'] != null) await expectLater(find.byType(AlertDialog), matchesGoldenFile('/tmp/minute.png'));
  });
}

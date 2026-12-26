import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/sports_row_card.dart';
import 'package:vesper/ui/look.dart';

import 'real_fonts.dart';

void main() {
  setUpAll(realFonts);

  testWidgets('a narrow card still says who plays', (t) async {
    final g = {'id': 'g1', 'kind': 'team', 'sport': 'soccer', 'league': 'Premier League', 'home': 'Aston Villa', 'away': 'Leeds United', 'state': 'pre', 'start': 1798288200};
    for (final w in [330.0, 357.0, 520.0]) {
      await t.pumpWidget(MaterialApp(theme: buildTheme(Colors.green), home: Scaffold(body: Center(child: SizedBox(width: w, child: RowCard(g))))));
      expect(t.takeException(), isNull, reason: '$w wide');
      for (final name in ['Aston Villa', 'Leeds United']) {
        final p = t.renderObject<RenderParagraph>(find.text(name));
        expect(p.didExceedMaxLines, isFalse, reason: '$name at $w');
      }
      expect(find.text('Open'), findsOneWidget);
    }
  });
}

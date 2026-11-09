import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/color_picker.dart';
import 'package:vesper/ui/look.dart';

void main() {
  test('saved colors read back in order, each once, however they were written', () {
    expect(savedAccents(null), isEmpty);
    expect(savedAccents('#123abc 0A84FF  #123ABC nonsense #12'), ['#123ABC', '#0A84FF']);
  });

  group('the accent picker', () {
    late Directory d;
    late Store s;

    Future<void> open(WidgetTester t) async {
      d = Directory.systemTemp.createTempSync('vcolor');
      s = (await t.runAsync(() async => Store(p.join(d.path, 's.db'), d.path, p.join(d.path, 'rec'))))!;
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SingleChildScrollView(child: AccentPicker())))));
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        s.dispose();
      });
      d.deleteSync(recursive: true);
    }

    Future<void> make(WidgetTester t, String hex) async {
      await t.tap(find.byTooltip('Any color'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), hex);
      await t.pump(const Duration(milliseconds: 200));
    }

    testWidgets('keeps several colors you made, and each can be picked again', (t) async {
      await open(t);
      await make(t, '#123ABC');
      await t.tap(find.text('Save color'));
      await t.pumpAndSettle();
      await make(t, '#E05A1F');
      await t.tap(find.text('Save color'));
      await t.pumpAndSettle();
      expect(s.pref(savedAccentsPref), '#123ABC #E05A1F');
      expect(s.pref('accent'), '#E05A1F', reason: 'saving picks the color too');
      expect(find.byTooltip('#123ABC, saved'), findsOneWidget);
      expect(find.byTooltip('#E05A1F, saved'), findsOneWidget);

      await t.tap(find.byTooltip('Green'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('#123ABC, saved'));
      await t.pumpAndSettle();
      expect(s.pref('accent'), '#123ABC');
      expect(find.text('Save color'), findsNothing, reason: 'picking a saved color does not open the editor');
      await close(t);
    });

    testWidgets('a saved color is removed from its own menu', (t) async {
      await open(t);
      s.setPref(savedAccentsPref, '#123ABC #E05A1F');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('#123ABC, saved'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove from saved'));
      await t.pumpAndSettle();
      expect(s.pref(savedAccentsPref), '#E05A1F');
      expect(find.byTooltip('#123ABC, saved'), findsNothing);
      await close(t);
    });

    testWidgets('a color already saved is not saved twice, and a full palette says so', (t) async {
      await open(t);
      await make(t, '#123ABC');
      await t.tap(find.text('Save color'));
      await t.pumpAndSettle();
      await make(t, '#123ABC');
      expect(find.text('Saved'), findsOneWidget);

      final full = [for (var i = 0; i < mostSavedAccents; i++) hexOf(Color(0xFF200000 + i * 0x101010))];
      s.setPref(savedAccentsPref, full.join(' '));
      await t.pumpAndSettle();
      await make(t, '#ABCDEF');
      await t.tap(find.text('Save color'));
      await t.pump();
      expect(find.textContaining('the most there can be'), findsOneWidget);
      expect(savedAccents(s.pref(savedAccentsPref)), full);
      await close(t);
    });
  });
}

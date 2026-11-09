import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/tv_box.dart';
import 'package:vesper/screens/box_apps.dart';
import 'package:vesper/screens/settings_box.dart';
import 'package:vesper/ui/look.dart';

/// A pretend box behind the channel, so these run with no Android underneath.
class _Box {
  _Box(WidgetTester t, this.state) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, _answer);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }

  static const channel = MethodChannel('vesper/box-test');
  final Map<String, Object?> state;
  final calls = <MethodCall>[];
  bool overlayScreen = true;
  bool boxListsSettings = false;

  Future<Object?> _answer(MethodCall c) async {
    calls.add(c);
    switch (c.method) {
      case 'setHome':
        state['home'] = c.arguments;
      case 'setStartWithTv':
        state['startWithTv'] = c.arguments;
      case 'askToOpenItself':
        return overlayScreen;
      case 'apps':
        return [
          {'package': 'com.example.films', 'label': 'Films', 'banner': true, 'picture': _png},
          {'package': 'com.example.radio', 'label': 'Radio', 'banner': false, 'picture': _png},
          if (boxListsSettings) {'package': 'com.android.tv.settings', 'label': 'Settings', 'banner': true, 'picture': _png},
        ];
      case 'open':
        return c.arguments == 'com.example.films';
      case 'openBoxSettings':
        return true;
    }
    return state;
  }
}

// The smallest PNG there is: one see-through pixel.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

Map<String, Object?> _googleTv({bool home = false, bool start = false, bool canOpen = false, String goes = 'box'}) =>
    {'home': home, 'homeGoes': goes, 'kind': 'googletv', 'startWithTv': start, 'canOpenItself': canOpen};

Future<void> _show(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(1600, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: w)));
  await t.pumpAndSettle();
}

void main() {
  test('the box\'s answer reads into a state', () {
    final b = BoxState.from(_googleTv(home: true, start: true, canOpen: true, goes: 'ask'));
    expect(b.home, isTrue);
    expect(b.homeGoes, HomeGoes.ask);
    expect(b.kind, BoxKind.googleTv);
    expect(b.startWithTv, isTrue);
    expect(b.canOpenItself, isTrue);
    final fire = BoxState.from(const {'kind': 'fire', 'homeGoes': 'vesper'});
    expect(fire.kind, BoxKind.fire);
    expect(fire.homeGoes, HomeGoes.vesper);
    expect(fire.home, isFalse, reason: 'anything missing reads as off');
  });

  testWidgets('with no box behind it, both switches show but cannot be turned on', (t) async {
    await _show(t, BoxSettings(box: TvBox(const MethodChannel('vesper/nobody'))));
    expect(find.text('Start Vesper with the TV'), findsOneWidget);
    expect(find.text('Use Vesper as the home screen'), findsOneWidget);
    expect(find.textContaining('Works on an Android TV box'), findsNWidgets(2));
    expect(t.widget<Switch>(find.byKey(const Key('box-start'))).onChanged, isNull);
    expect(t.widget<Switch>(find.byKey(const Key('box-home'))).onChanged, isNull);
  });

  testWidgets('starting with the TV asks for leave to open over the box\'s screen', (t) async {
    final box = _Box(t, _googleTv());
    await _show(t, BoxSettings(box: TvBox(_Box.channel)));
    expect(find.text('Allow'), findsNothing);
    await t.tap(find.byKey(const Key('box-start')));
    await t.pumpAndSettle();
    expect(box.calls.where((c) => c.method == 'setStartWithTv').single.arguments, isTrue);
    expect(find.text('Allow'), findsOneWidget, reason: 'the box has not allowed it yet');
    await t.tap(find.text('Allow'));
    await t.pumpAndSettle();
    expect(box.calls.any((c) => c.method == 'askToOpenItself'), isTrue);

    // Back from the box's settings with leave given, the step is gone.
    box.state['canOpenItself'] = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Allow'), findsNothing);
    expect(find.text('Vesper opens when the box starts or the TV wakes from sleep.'), findsOneWidget);
  });

  testWidgets('a box that hides that setting says so', (t) async {
    final box = _Box(t, _googleTv(start: true))..overlayScreen = false;
    await _show(t, BoxSettings(box: TvBox(_Box.channel)));
    await t.tap(find.text('Allow'));
    await t.pumpAndSettle();
    expect(box.calls.any((c) => c.method == 'askToOpenItself'), isTrue);
    expect(find.text(noOverlayScreenText), findsOneWidget);
  });

  testWidgets('on Google TV the home setting points to Button Mapper', (t) async {
    final box = _Box(t, _googleTv());
    await _show(t, BoxSettings(box: TvBox(_Box.channel)));
    await t.tap(find.byKey(const Key('box-home')));
    await t.pumpAndSettle();
    expect(box.calls.where((c) => c.method == 'setHome').single.arguments, isTrue);
    expect(find.textContaining('Button Mapper'), findsOneWidget);
    expect(find.text('Choose'), findsNothing, reason: 'Google TV has no screen for picking a home app');
  });

  testWidgets('a box that asks which home screen offers Choose', (t) async {
    _Box(t, _googleTv(home: true, goes: 'ask'));
    await _show(t, BoxSettings(box: TvBox(_Box.channel)));
    expect(find.text('Press Home and pick Vesper, then Always.'), findsOneWidget);
    expect(find.text('Choose'), findsOneWidget);
  });

  testWidgets('Fire TV says plainly that Amazon keeps Home', (t) async {
    _Box(t, {..._googleTv(home: true), 'kind': 'fire'});
    await _show(t, BoxSettings(box: TvBox(_Box.channel)));
    expect(find.textContaining('Amazon does not let apps change that'), findsOneWidget);
  });

  testWidgets('the Apps page lists the box\'s apps and opens one', (t) async {
    final box = _Box(t, _googleTv(home: true, goes: 'vesper'));
    await _show(t, BoxAppsScreen(box: TvBox(_Box.channel)));
    expect(find.text('Box settings'), findsOneWidget);
    expect(find.text('Films'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);
    await t.tap(find.text('Films'));
    await t.pumpAndSettle();
    expect(box.calls.where((c) => c.method == 'open').single.arguments, 'com.example.films');
    await t.tap(find.text('Radio'));
    await t.pumpAndSettle();
    expect(find.text(appWontOpenText), findsOneWidget, reason: 'that one is gone from the box');
    await t.tap(find.text('Box settings'));
    await t.pumpAndSettle();
    expect(box.calls.any((c) => c.method == 'openBoxSettings'), isTrue);
  });

  testWidgets('a box that lists its own Settings gets no second Box settings', (t) async {
    _Box(t, _googleTv(home: true, goes: 'vesper')).boxListsSettings = true;
    await _show(t, BoxAppsScreen(box: TvBox(_Box.channel)));
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Box settings'), findsNothing);
  });
}

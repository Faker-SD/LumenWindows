import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier, immutable;
import 'package:flutter/services.dart';

/// Where the Home button goes on this box right now.
enum HomeGoes {
  /// Straight to Vesper.
  vesper,

  /// The box asks which home screen to use.
  ask,

  /// The box's own home screen.
  box,
}

/// Which kind of box, so the home screen setting can say what works on it.
enum BoxKind { googleTv, androidTv, fire, other }

@immutable
class BoxState {
  const BoxState({required this.home, required this.homeGoes, required this.kind, required this.startWithTv, required this.canOpenItself});

  factory BoxState.from(Map<Object?, Object?> m) => BoxState(
    home: m['home'] == true,
    homeGoes: switch (m['homeGoes']) {
      'vesper' => HomeGoes.vesper,
      'ask' => HomeGoes.ask,
      _ => HomeGoes.box,
    },
    kind: switch (m['kind']) {
      'googletv' => BoxKind.googleTv,
      'androidtv' => BoxKind.androidTv,
      'fire' => BoxKind.fire,
      _ => BoxKind.other,
    },
    startWithTv: m['startWithTv'] == true,
    canOpenItself: m['canOpenItself'] == true,
  );

  /// "Use Vesper as the home screen" is on.
  final bool home;
  final HomeGoes homeGoes;
  final BoxKind kind;

  /// "Start Vesper with the TV" is on.
  final bool startWithTv;

  /// The box lets Vesper open over its own home screen ("Display over other apps").
  final bool canOpenItself;
}

/// One of the box's other apps, for the Apps page.
@immutable
class BoxApp {
  const BoxApp({required this.package, required this.label, required this.banner, required this.picture});
  final String package;
  final String label;

  /// True for a wide TV banner, false for a square icon.
  final bool banner;
  final Uint8List picture;
}

/// Vesper and the box it runs on: being its home screen, opening when the TV
/// turns on, and opening the box's other apps. Android only. Nothing leaves
/// the device. The box remembers these, not Vesper's database, since the box
/// acts on them while Vesper is closed.
class TvBox {
  TvBox([this._channel = const MethodChannel('vesper/box')]);
  final MethodChannel _channel;

  /// Null where there is no box to ask, such as a PC.
  final state = ValueNotifier<BoxState?>(null);

  /// True on an Android box, where these settings do something.
  bool get here => Platform.isAndroid;

  Future<BoxState?> _call(String method, [Object? arg]) async {
    try {
      final m = await _channel.invokeMapMethod<Object?, Object?>(method, arg);
      if (m != null) state.value = BoxState.from(m);
    } on MissingPluginException {
      // No box behind the channel.
    } on PlatformException {
      // The box said no; what it said before still stands.
    }
    return state.value;
  }

  /// Asks the box again, such as after the person comes back from its settings.
  Future<BoxState?> refresh() => _call('state');

  Future<BoxState?> setHome(bool on) => _call('setHome', on);

  Future<BoxState?> setStartWithTv(bool on) => _call('setStartWithTv', on);

  Future<bool> _ask(String method, [Object? arg]) async {
    try {
      return await _channel.invokeMethod<bool>(method, arg) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the box's screen for letting Vesper open itself. False if the box hides it.
  Future<bool> askToOpenItself() => _ask('askToOpenItself');

  /// Opens the box's screen for picking a home app. False if it has none.
  Future<bool> askForHome() => _ask('askForHome');

  Future<bool> open(String package) => _ask('open', package);

  Future<bool> openBoxSettings() => _ask('openBoxSettings');

  Future<List<BoxApp>> apps() async {
    try {
      final list = await _channel.invokeListMethod<Map<Object?, Object?>>('apps') ?? const [];
      return [
        for (final m in list)
          BoxApp(package: m['package']! as String, label: m['label']! as String, banner: m['banner'] == true, picture: m['picture']! as Uint8List),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}

final tvBox = TvBox();

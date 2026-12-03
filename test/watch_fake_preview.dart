import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:vesper/core/data/player_prefs.dart' show ContentLanguage;
import 'package:vesper/screens/watch/watch_preview.dart';

// A stand-in for the hover card's preview player: nothing plays, and a test
// says by hand when the picture shows.

class FakePreviewDeck implements PreviewDeck {
  final opens = <(String, double)>[];

  /// The audio language each open asked for, in step with [opens].
  final languages = <ContentLanguage?>[];
  int stops = 0;
  bool? sound;
  bool gone = false;
  final _showing = ValueNotifier(false);

  @override
  ValueListenable<bool> get showing => _showing;

  /// The first frame arrives.
  void show() => _showing.value = true;

  @override
  Future<void> open(String url, double at, {ContentLanguage? language, String? audio, bool loop = false}) async {
    opens.add((url, at));
    languages.add(language);
    _showing.value = false;
  }

  @override
  Future<void> stop() async {
    stops++;
    _showing.value = false;
  }

  @override
  Future<void> setSound(bool on) async => sound = on;

  @override
  Future<void> dispose() async => gone = true;

  @override
  Widget view() => const ColoredBox(key: ValueKey('fake preview'), color: Color(0xFF00FF00));
}

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';

import 'sources/failure.dart';

/// Speech on a TV. Android does the listening, through its own speech screen, so
/// Vesper needs no recognizer and sends nothing anywhere itself.
class Voice {
  static const _channel = MethodChannel('vesper/voice');

  /// False on a box with no speech service an app may use, such as a Fire TV,
  /// where a mic would only ever say it can't listen. True until [check] says.
  final able = ValueNotifier(true);

  /// Asks the box once, at start.
  Future<void> check() async {
    try {
      able.value = await _channel.invokeMethod<bool>('canListen') ?? false;
    } on MissingPluginException {
      able.value = false;
    } on PlatformException {
      able.value = false;
    }
  }

  /// What was said, or null if the person backed out. Throws a [VoiceFailure]
  /// that says why it could not listen.
  Future<String?> listen() async {
    try {
      final said = await _channel.invokeMethod<String>('listen');
      final text = said?.trim();
      return text == null || text.isEmpty ? null : text;
    } on MissingPluginException {
      throw const VoiceFailure(noSpeechText);
    } on PlatformException catch (e) {
      throw VoiceFailure(_words(e.code));
    }
  }

  String _words(String code) => switch (code) {
    'no_service' => noSpeechText,
    'refused' => micRefusedText,
    'no_mic' => noMicText,
    'not_heard' => notHeardText,
    _ => noSpeechText,
  };

  /// The system asking from outside: a search to run, or the search key.
  void answer({required void Function(String text) search, required void Function() listen}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'search') search('${call.arguments ?? ''}');
      if (call.method == 'listen') listen();
    });
  }
}

class VoiceFailure implements Exception {
  const VoiceFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

final voice = Voice();

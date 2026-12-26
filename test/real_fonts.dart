import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/ui/look.dart' show uiFont;

/// The fonts Lumen shows, for tests that lay out whole screens: the test font's letters are as wide as they are tall,
/// so rows that fit in real life overflow. Windows' own where the tests run on Windows, one much like it elsewhere, and
/// the icons of the Flutter that runs the test, wherever it is installed. One that isn't there is left out.
Future<void> realFonts() async {
  final text = Platform.isWindows
      ? const [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\seguisb.ttf', r'C:\Windows\Fonts\segoeuib.ttf']
      : const ['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf'];
  final flutter = Platform.environment['FLUTTER_ROOT'];
  // <flutter>/bin/cache/artifacts/engine/<platform>/flutter_tester
  final kept = flutter != null ? p.join(flutter, 'bin', 'cache', 'artifacts') : p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)));
  for (final (family, files) in [
    for (final f in {uiFont ?? 'Roboto', 'Segoe UI'}) (f, text),
    ('MaterialIcons', [p.join(kept, 'material_fonts', 'MaterialIcons-Regular.otf')]),
  ]) {
    final l = FontLoader(family);
    for (final f in files) {
      if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }
}

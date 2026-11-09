import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

bool? _tv;

/// A Samsung TV. To Dart it looks like Linux, so the Samsung build says so
/// itself, with `--dart-define=vesper.tizen=true`. See docs/TV.md.
const isTizen = bool.fromEnvironment('vesper.tizen');

/// True on Android, since this app has no phone build, on a Samsung TV, and on
/// Windows with VESPER_TV=1, so the TV layout can be tried with arrow keys,
/// Enter and Escape.
bool get isTv => _tv ??= isTizen || Platform.isAndroid || (Platform.isWindows && Platform.environment['VESPER_TV'] == '1');

/// Tests force TV mode on and off here. Null goes back to asking the platform.
set tvMode(bool? on) => _tv = on;

/// The tallest screen attached, in pixels, or null if none reports its size.
int? get screenLines {
  int? most;
  for (final d in PlatformDispatcher.instance.displays) {
    final lines = d.size.shortestSide.round();
    if (lines > (most ?? 0)) most = lines;
  }
  return most;
}

/// A TV has no window to move, no folder view and no browser to hand a link to.
bool get hasWindow => !Platform.isAndroid && !isTizen;
bool get canRevealFiles => !Platform.isAndroid && !isTizen;
bool get canOpenLinks => !Platform.isAndroid && !isTizen;

/// What a low-end box can afford, in one place. A Fire TV stick has about 1 GB
/// of memory, and the desktop's numbers would get the app killed there.
class Budget {
  const Budget({required this.imageCacheMb, required this.imageCount, required this.posterWidth, required this.logoWidth, required this.crestWidth, required this.backdropWidth, required this.playerForwardMb, required this.tileForwardMb, required this.tileBackMb, required this.multiTiles});
  final int imageCacheMb;
  final int imageCount;
  final int posterWidth;
  final int logoWidth;
  final int crestWidth;
  final int backdropWidth;

  /// The player's own read-ahead, separate from the live rewind buffer.
  final int playerForwardMb;
  final int tileForwardMb;
  final int tileBackMb;

  /// Each Multi tile is a decoder, so a box holds far fewer than a PC.
  final int multiTiles;

  /// A muted preview of a title, on a hover card or a TV banner, is one more
  /// decoder. A box that holds only one shows the picture instead.
  bool get previewClips => multiTiles >= 4;
}

const desktopBudget = Budget(imageCacheMb: 100, imageCount: 1000, posterWidth: 360, logoWidth: 240, crestWidth: 160, backdropWidth: 1280, playerForwardMb: 32, tileForwardMb: 16, tileBackMb: 4, multiTiles: 9);
const tvBudget = Budget(imageCacheMb: 48, imageCount: 400, posterWidth: 280, logoWidth: 180, crestWidth: 120, backdropWidth: 960, playerForwardMb: 16, tileForwardMb: 8, tileBackMb: 2, multiTiles: 4);

/// A Samsung TV draws video on one plane of its own, so Multi holds one tile
/// until a TV shows it can do more.
const tizenBudget = Budget(imageCacheMb: 48, imageCount: 400, posterWidth: 280, logoWidth: 180, crestWidth: 120, backdropWidth: 960, playerForwardMb: 16, tileForwardMb: 8, tileBackMb: 2, multiTiles: 1);

Budget get budget => isTizen ? tizenBudget : (isTv ? tvBudget : desktopBudget);

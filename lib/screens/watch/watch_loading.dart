import 'package:flutter/material.dart';

import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_hero.dart' show watchArt;

/// What shows while a film or episode gets ready: the title's own wide picture
/// across the screen, darkened, its logo in the middle, and one quiet line
/// saying what is happening. The same layer shows while the best stream is
/// found and while the player starts, so the two run together as one.
class WatchLoadingLayer extends StatelessWidget {
  const WatchLoadingLayer({super.key, required this.title, this.background, this.logo, this.line, required this.status});
  final String title;
  final String? background;
  final String? logo;

  /// "S1 · E2 · Lawnmower Dog", for an episode.
  final String? line;

  /// "Finding the best stream", "Starting".
  final String status;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final back = webArt(watchArt(background, wide: true));
    final name = Text(
      title,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: wt(34, w: FontWeight.w700, height: 1.15),
    );
    final mark = webArt(logo);
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (back != null)
            NetImage(
              back,
              fit: BoxFit.cover,
              cacheWidth: (width * dpr).round(),
              failed: const SizedBox.shrink(),
              // The picture eases in rather than popping over the black.
              frameBuilder: (_, child, frame, sync) => AnimatedOpacity(opacity: sync || frame != null ? 1 : 0, duration: motion(context, const Duration(milliseconds: 300)), child: child),
            ),
          // Darker toward the foot, where the logo and the bar sit (the owner, 2026-12-22: in the middle, lower).
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Color(0x8C000000), Color(0xE6000000)], stops: [0, .45, 1]),
            ),
          ),
          Align(
            alignment: const Alignment(0, 0.5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (mark == null)
                    name
                  else
                    SizedBox(
                      width: 420,
                      height: 150,
                      child: NetImage(
                        mark,
                        fit: BoxFit.contain,
                        cacheWidth: (420 * dpr).round(),
                        failed: Center(child: name),
                      ),
                    ),
                  if (line != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        line!,
                        textAlign: TextAlign.center,
                        style: wt(15, c: W0.text2),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: SizedBox(
                      width: 300,
                      child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(minHeight: 5, color: accentNow, backgroundColor: Colors.white24)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(status, style: wt(15, w: FontWeight.w600, c: W0.text2)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

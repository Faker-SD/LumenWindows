import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart' show MetaPreview;
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_preview.dart';

/// Trailer on a title's page: a piece of the film itself, in a window over the
/// page, the clip a hover card plays but large and with sound (the owner's
/// call, 2026-11-10, after YouTube's trailers would not play inside Vesper).
/// The title's picture shows until the clip starts, and again after it.
Future<void> watchPlayClip(BuildContext context, MetaPreview m) async {
  final was = watchPreviews.sound;
  // The page's own preview of this title is let go first: the window's clip
  // is the same title, and would otherwise share its turn and stop with it.
  watchPreviews.release();
  watchPreviews.setSound(true);
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (d) => Center(
      child: FractionallySizedBox(
        widthFactor: 0.78,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (m.background ?? m.poster case final art?) NetImage(art, fit: BoxFit.cover, failed: const SizedBox.expand()),
                  WatchPreviewClip(m, after: const Duration(milliseconds: 400)),
                  Positioned(
                    right: 12,
                    top: 12,
                    child: IconButton.filledTonal(tooltip: 'Close', onPressed: () => Navigator.of(d).pop(), icon: const Icon(Icons.close_rounded)),
                  ),
                  Positioned(
                    left: 18,
                    bottom: 14,
                    child: Text(m.name, style: wt(18, w: FontWeight.w700).copyWith(shadows: const [Shadow(blurRadius: 8)])),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  watchPreviews.setSound(was);
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/settings_data.dart' show sizeText;
import '../../core/data/watch_download_data.dart';
import '../../core/downloads/downloader.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

/// Under a film or an episode while it downloads: a bar, how much is done,
/// what is left and how fast (the owner's ask, 2026-11-10). Nothing otherwise.
class DownloadProgress extends StatelessWidget {
  const DownloadProgress({super.key, required this.type, this.id, required this.videoId});
  final String type;

  /// The title's id; without it, the episode is found by its own id.
  final String? id;
  final String videoId;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final id0 = id;
    final row = id0 == null ? s.sql('SELECT * FROM me.watch_download WHERE video_id = ?', [videoId]).firstOrNull : null;
    final d = id0 != null ? s.downloadOf(type, id0, videoId) : (row == null ? null : WatchDownload.fromRow(row));
    if (d == null || d.done || d.state == DownloadState.failed) return const SizedBox.shrink();
    final dl = Downloader.of(s);
    return ListenableBuilder(
      listenable: dl,
      builder: (_, _) {
        final live = dl.liveOf(d);
        final got = live?.got ?? d.got;
        final size = live?.size ?? d.size;
        final part = size == null || size <= 0 ? null : got / size;
        final speed = live?.speed ?? 0;
        final words = [
          if (d.state == DownloadState.paused) 'Paused' else 'Downloading',
          if (part != null) '${(part * 100).floor()}%',
          if (size != null) '${sizeText((size - got).clamp(0, size))} left',
          if (speed > 0) '${sizeText(speed.round())}/s',
        ];
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: part?.clamp(0, 1), minHeight: 5, backgroundColor: W0.variant, color: d.state == DownloadState.paused ? W0.text3 : W0.accent),
              ),
              const SizedBox(height: 4),
              Text(words.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text2)),
            ],
          ),
        );
      },
    );
  }
}

OverlayEntry? _toast;
Timer? _toastEnd;

/// A small pop at the top, in the middle, for a few seconds: what's downloading and a way to it. A click goes
/// straight to Downloads (the owner, 2026-12-05: smaller and nicer than the old box at the right).
void tellTopRight(BuildContext context, String text, {VoidCallback? onOpen}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastEnd?.cancel();
  _toast?.remove();
  final going = text.startsWith('Downloading');
  // the app's own router, from the top layer, when the page's isn't in reach
  final router = GoRouter.maybeOf(overlay.context);
  final entry = _toast = OverlayEntry(
    builder: (_) => Positioned(
      top: 18,
      left: 0,
      right: 0,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * -14), child: child)),
          child: Material(
            color: const Color(0xF21C1F2B),
            elevation: 10,
            shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: 0.12))),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () {
                _drop();
                (onOpen ?? () => router?.push('/watch/downloads'))();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 7, 16, 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFF6A3D)),
                        child: Icon(going ? Icons.downloading_rounded : Icons.download_done_rounded, size: 17, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w700))),
                      const SizedBox(width: 10),
                      Text('View', style: ts(12.5, w: FontWeight.w800, c: const Color(0xFFFF8A65))),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFFFF8A65)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  _toastEnd = Timer(const Duration(seconds: 4), _drop);
}

void _drop() {
  _toastEnd?.cancel();
  _toast?.remove();
  _toast = null;
}

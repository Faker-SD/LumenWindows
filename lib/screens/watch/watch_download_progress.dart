import 'dart:async';

import 'package:flutter/material.dart';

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

/// A word at the top right for a few seconds, such as where a download goes.
/// It leaves by itself, on any page (the owner's ask, 2026-11-10).
void tellTopRight(BuildContext context, String text, {VoidCallback? onOpen}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastEnd?.cancel();
  _toast?.remove();
  final entry = _toast = OverlayEntry(
    builder: (_) => Positioned(
      top: 44,
      right: 24,
      child: Material(
        color: Ink0.raised,
        elevation: 12,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            _drop();
            onOpen?.call();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.download_rounded, size: 20, color: W0.accent),
                  const SizedBox(width: 12),
                  Flexible(child: Text(text, style: ts(14.5, w: FontWeight.w600))),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  _toastEnd = Timer(const Duration(seconds: 5), _drop);
}

void _drop() {
  _toastEnd?.cancel();
  _toast?.remove();
  _toast = null;
}

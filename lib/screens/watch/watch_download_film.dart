import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/watch_download_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_play.dart';
import 'watch_downloads.dart';

const watchDownloadFilmPath = '/watch/downloads/film';

/// One film kept on this PC, as a show's page is (the owner's ask,
/// 2026-11-10): its picture, size and quality, then Play, its page, its
/// folder and Delete. Clicking a film in Downloads opens this.
class WatchDownloadFilm extends StatelessWidget {
  const WatchDownloadFilm({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final d = [for (final x in s.downloads()) if (x.done && !x.isEpisode && x.id == id) x].firstOrNull;
    final side = W0.side(context);
    void back() => context.canPop() ? context.pop() : context.go('/watch/downloads');
    return ListView(
      padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 16 : W0.top, side, 56),
      children: [
        Align(alignment: Alignment.centerLeft, child: WPill('Downloads', icon: Icons.arrow_back_rounded, onTap: back)),
        const SizedBox(height: 22),
        if (d == null)
          Text('This film is not on this PC now.', style: wt(18, w: FontWeight.w700))
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(12), child: downloadArt(context, d, width: 300, height: 169)),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(30, w: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text([?RegExp(r'\d{4}').firstMatch(d.year ?? '')?[0], downloadLine(d, null)].where((t) => t.isNotEmpty).join(' · '), style: wt(14, c: W0.text2)),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        WPill('Play', icon: Icons.play_arrow_rounded, on: true, onTap: () => playDownload(context, d)),
                        WPill('Open its page', icon: Icons.open_in_new_rounded, onTap: () => context.push('/watch/title/${Uri.encodeComponent(d.type)}/${Uri.encodeComponent(d.id)}')),
                        if (d.path case final path?) WPill('Show in folder', icon: Icons.folder_open_rounded, onTap: () => showInFolder(path)),
                        WPill(
                          'Delete',
                          icon: Icons.delete_outline_rounded,
                          onTap: () async {
                            if (await askRemoveDownload(context, [d], what: d.name) && context.mounted) back();
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

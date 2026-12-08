import 'package:flutter/material.dart';

import '../core/addons/streams.dart';
import '../core/brain/addon_events.dart';
import '../ui/look.dart';

// Multi's pickers, kept apart so addon_multi.dart stays under the size convention: an addon's event picked by
// hand when a game's names didn't find it, and one of a game's streams.

/// The addons' live events, with a box to find one: the one picked, or null.
Future<AddonEvent?> pickAddonEvent(BuildContext context, List<AddonEvent> all, String game) => showDialog<AddonEvent>(
  context: context,
  builder: (c) {
    var q = '';
    return StatefulBuilder(
      builder: (c, set) {
        final words = q.trim().toLowerCase();
        final l = words.isEmpty ? all : all.where((e) => '${e.meta.name} ${e.meta.description ?? ''} ${e.addonName}'.toLowerCase().contains(words)).toList();
        return AlertDialog(
          backgroundColor: Ink0.panel,
          title: Text('Which one is $game?', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
          content: SizedBox(
            width: 560,
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lumen didn\'t find it by its names. Pick it from what your addons have on:', style: ts(13.5, c: Ink0.dim)),
                const SizedBox(height: 10),
                TextField(
                  autofocus: true,
                  onChanged: (v) => set(() => q = v),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Find a team or a league', isDense: true),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: l.isEmpty
                      ? Center(child: Text(all.isEmpty ? 'Your addons have nothing on right now.' : 'Nothing by that name.', style: ts(14, c: Ink0.dim)))
                      : ListView(
                          children: [
                            for (final e in l)
                              ListTile(
                                title: Text(e.meta.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  [e.addonName, if ((e.meta.description ?? '').isNotEmpty) e.meta.description!].join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(12.5, c: Ink0.dim),
                                ),
                                trailing: const Icon(Icons.add_rounded),
                                onTap: () => Navigator.pop(c, e),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  },
);

/// One of a game's streams to play: the one picked, or null.
Future<WatchStream?> pickStream(BuildContext context, List<WatchStream> l, String title) => showDialog<WatchStream>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: Ink0.panel,
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
    content: SizedBox(
      width: 520,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final w in l)
            ListTile(
              title: Text(w.label.isEmpty ? w.addonName : w.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(w.lines.join('  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
              onTap: () => Navigator.pop(c, w),
            ),
        ],
      ),
    ),
  ),
);

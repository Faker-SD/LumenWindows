import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/addon_events.dart';
import '../core/data/sports_data.dart' show SportsData;
import '../core/db.dart';
import '../ui/look.dart';
import 'game_addon_preview.dart';
import 'watch/watch_go.dart' show watchGoPath;

/// The game whose addon event plays now, with every addon's event for it as its page found them: the player's
/// Sources offers the others' streams too (the owner, 2026-12-21, as on the TV).
({Row0 g, List<AddonEvent> events})? addonGamePlaying;

/// This game in the addons' live events (a "Live Sports" addon), under the channels: each plays at once,
/// where its links are (the owner, 2026-12-04). Nothing shows when no addon lists it.
class GameAddonEvents extends StatefulWidget {
  const GameAddonEvents(this.g, {super.key, required this.onOpen, this.lead = false});
  final Row0 g;

  /// With the lists off: in the channels' place, saying so while it looks, the addon picked last first, and the
  /// first opened at once when Settings → Sports says so (the owner, 2026-12-21).
  final bool lead;

  /// Told first, so the preview lets go of its stream.
  final VoidCallback onOpen;
  @override
  State<GameAddonEvents> createState() => _GameAddonEventsState();
}

class _GameAddonEventsState extends State<GameAddonEvents> {
  List<AddonEvent> _found = const [];
  String _for = '';

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final id = '${g['id']}';
    if (_for != id) {
      _for = id;
      _found = const [];
      addonEventsFor(
        context.storeOnce,
        home: '${g['home'] ?? ''}',
        away: '${g['away'] ?? ''}',
        homeShort: '${g['home_short'] ?? ''}',
        awayShort: '${g['away_short'] ?? ''}',
        // shown as each addon answers, not once the slowest has
        onSome: (l) {
          if (mounted && _for == id) setState(() => _found = l);
        },
      ).then((l) {
        if (mounted && _for == id) setState(() => _found = l);
      });
    }
    if (_found.isEmpty) {
      return widget.lead ? Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Looking for this game in your addons…', style: ts(15, c: Ink0.dim))) : const SizedBox.shrink();
    }
    final s = context.storeOnce;
    final fav = s.pref(_lastAddonPref) ?? '';
    final found = [..._found.where((e) => e.addonName == fav), ..._found.where((e) => e.addonName != fav)];
    if (widget.lead && s.gameAddonAuto && _auto != id) {
      _auto = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(found.first, id);
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Section('From your addons'),
        for (final e in found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card0(
              autofocus: widget.lead && e == found.first,
              onTap: () => _open(e, id),
              pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: _line(e),
            ),
          ),
      ],
    );
  }

  String _auto = '';

  void _open(AddonEvent e, String id) {
    context.storeOnce.setPref(_lastAddonPref, e.addonName);
    widget.onOpen();
    // straight to its best stream, full size, as on the phone and the TV (the owner, 2026-12-21);
    // when none plays, the go page opens the list to choose by hand. What it played is kept for the
    // preview, which plays it once the page is on screen again (game_addon_preview.dart).
    lastAddonPlay = null;
    addonGamePlaying = (g: widget.g, events: List.of(_found));
    stopAddonPreview(id);
    unawaited(
      context.push(watchGoPath(e.meta.type, e.meta.id, from: e.addonId)).then((_) {
        final p = lastAddonPlay;
        if (p != null && p.id == e.meta.id) keepAddonPreview(id, e.meta.name, p.url, p.path);
      }),
    );
  }

  Widget _line(AddonEvent e) => Row(
    children: [
      Logo0(e.meta.poster, e.meta.name, size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              e.meta.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(15, w: FontWeight.w500),
            ),
            Text(
              e.addonName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(13, c: Ink0.dim),
            ),
          ],
        ),
      ),
      const SizedBox(width: 10),
      const Icon(Icons.play_arrow_rounded, size: 21, color: Ink0.dim),
    ],
  );
}

/// The addon whose event for a game was opened last: listed first on the next game's page.
const _lastAddonPref = 'lumen.game_addon_last';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/addon_events.dart';
import '../core/data/sports_data.dart' show SportsData;
import '../core/db.dart';
import '../core/sources/normalize.dart' show norm;
import '../ui/look.dart';
import 'game_addon_preview.dart';
import 'game_window.dart';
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
    final fav = s.pref(lastAddonPref) ?? '';
    final found = [..._found.where((e) => e.addonName == fav), ..._found.where((e) => e.addonName != fav)];
    if (widget.lead && s.gameAddonAuto && _auto != id) {
      _auto = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tap(found.first, id);
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Section('From your addons'),
        for (final e in found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GestureDetector(
              onSecondaryTapDown: (d) => _menu(e, id, d.globalPosition),
              child: Card0(
                autofocus: widget.lead && e == found.first,
                onTap: () => _tap(e, id),
                pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: _line(e),
              ),
            ),
          ),
      ],
    );
  }

  String _auto = '';

  /// A right click on an addon: here, or in a window of its own for another screen (the owner, 2026-12-26).
  Future<void> _menu(AddonEvent e, String id, Offset at) async {
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: Ink0.solid,
      items: [
        menuLine('open', Icons.play_arrow_rounded, 'Open'),
        if (gameWindows) menuLine('window', Icons.open_in_new_rounded, 'Open in another window'),
      ],
    );
    if (!mounted || v == null) return;
    if (v == 'open') return _open(e, id);
    context.storeOnce.setPref(lastAddonPref, e.addonName);
    setState(() => _starting = e.meta.id);
    final say = ScaffoldMessenger.maybeOf(context);
    final ok = await eventInWindow(context, widget.g, e);
    if (!ok) say?.showSnackBar(SnackBar(content: Text('${e.addonName} has nothing to play for this game yet.'), width: 460));
    if (mounted) setState(() => _starting = null);
  }

  /// Played in the page's preview (the owner, 2026-12-22, as on the TV); clicked again, or with Settings → Sports
  /// saying so, full screen. When it has nothing to play here, the full player looks further.
  Future<void> _tap(AddonEvent e, String id) async {
    final s = context.storeOnce;
    final path = watchGoPath(e.meta.type, e.meta.id, from: e.addonId);
    final now = addonPreviews.value[id];
    if (s.pref(addonFullPref) == '1' || (now != null && now.path == path)) return _open(e, id);
    s.setPref(lastAddonPref, e.addonName);
    setState(() => _starting = e.meta.id);
    final url = await addonEventLink(s, e);
    if (!mounted || _for != id) return;
    setState(() => _starting = null);
    if (url == null) return _open(e, id);
    addonGamePlaying = (g: widget.g, events: List.of(_found));
    keepAddonPreview(id, e.meta.name, url, path);
  }

  String? _starting;

  void _open(AddonEvent e, String id) {
    context.storeOnce.setPref(lastAddonPref, e.addonName);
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
              // one whose name is blank to the eye (his Sports Streams) reads as its game
              norm(e.meta.name).isEmpty ? '${widget.g['home'] ?? ''} vs ${widget.g['away'] ?? ''}' : e.meta.name,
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
      if (_starting == e.meta.id) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) else const Icon(Icons.play_arrow_rounded, size: 21, color: Ink0.dim),
    ],
  );
}

/// Settings → Sports: an addon's event opens full screen at once, in place of the game's preview first.
const addonFullPref = 'sports.addon_full';

/// The addon whose event for a game was opened last: listed first on the next game's page.
const lastAddonPref = 'lumen.game_addon_last';

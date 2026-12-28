import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/addon_events.dart';
import '../core/data/sports_data.dart' show SportsData;
import '../core/db.dart';
import '../core/sources/normalize.dart' show norm;
import '../ui/look.dart';
import 'game_addon_preview.dart';
import 'game_feeds.dart' show PlayingBars;
import 'game_window.dart';
import 'watch/watch_go.dart' show watchGoPath;

/// The game whose addon event plays now, with every addon's event for it as its page found them: the player's
/// Sources offers the others' streams too (the owner, 2026-12-21, as on the TV).
({Row0 g, List<AddonEvent> events})? addonGamePlaying;

/// This game in the addons' live events (a "Live Sports" addon), under the channels: each plays at once,
/// where its links are (the owner, 2026-12-04). Nothing shows when no addon lists it.
class GameAddonEvents extends StatefulWidget {
  const GameAddonEvents(this.g, {super.key, required this.onOpen, this.lead = false, this.visit});
  final Row0 g;

  /// The page itself: its first addon opens by itself once for each time a game is pressed, not on coming back.
  final Object? visit;

  /// With the lists off: in the channels' place, saying so while it looks (the owner, 2026-12-21).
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
      _all = false;
      _starting = null;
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
        if (mounted && _for == id) {
          setState(() {
            _found = l;
            _all = true;
          });
        }
      });
    }
    if (_found.isEmpty) {
      return widget.lead ? Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Looking for this game in your addons…', style: ts(15, c: Ink0.dim))) : const SizedBox.shrink();
    }
    final s = context.storeOnce;
    final found = _once(_found);
    if (s.gameAddonAuto && g['state'] == 'in' && _went[widget.visit ?? this] != id && (_all || found.first.addonId == firstLiveAddon(s))) {
      _went[widget.visit ?? this] = id;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_openFirst(found, id)));
    }
    return ValueListenableBuilder(
      valueListenable: addonPreviews,
      // a finished game shows its highlights there
      builder: (_, on, _) => _list(found, id, _over ? null : on[id]?.path),
    );
  }

  Widget _list(List<AddonEvent> found, String id, String? playing) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Section('From your addons'),
        for (final e in found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GestureDetector(
              onSecondaryTapDown: (d) => _menu(e, id, d.globalPosition),
              child: AddonEventRow(
                e,
                title: _titleOf(e),
                playing: playing != null && _same(e).any((x) => _path(x) == playing),
                starting: _starting == _path(e),
                autofocus: widget.lead && e == found.first,
                onTap: () => _tap(e, id),
              ),
            ),
          ),
      ],
    );
  }

  static final _went = Expando<String>('first addon opened');
  final _since = Stopwatch()..start();

  /// Pressing a game goes straight into it when Settings → Sports says so (the owner, 2026-12-27): the first of the
  /// person's addons that has something to play, full screen. Nothing when he has gone on to something else meanwhile.
  Future<void> _openFirst(List<AddonEvent> found, String id) async {
    bool still() => mounted && _for == id && (ModalRoute.of(context)?.isCurrent ?? true) && _since.elapsed < const Duration(seconds: 15);
    if (!still() || _starting != null) return;
    if (addonPreviews.value.containsKey(id) && addonPreviewFull(id)) return;
    final s = context.storeOnce;
    for (final e in found) {
      for (final x in _same(e)) {
        setState(() => _starting = _path(e));
        final l = await addonEventLinks(s, x);
        if (!still() || _starting != _path(e)) return;
        if (l.isNotEmpty) return _open(x, id);
      }
    }
    setState(() => _starting = null);
  }

  bool _all = false;

  bool get _over => widget.g['state'] == 'post';

  /// One row for each addon: some list a game twice, "A vs B" and "A at B" (the owner, 2026-12-27: it read double).
  /// The other is asked when the first has nothing. Not in baseball, where two teams can play twice in a day.
  List<AddonEvent> _once(List<AddonEvent> l) {
    final seen = <int>{};
    return [for (final e in l) if (_twice || seen.add(e.addonId)) e];
  }

  bool get _twice => widget.g['sport'] == 'Baseball';
  List<AddonEvent> _same(AddonEvent e) => _twice ? [e] : [for (final x in _found) if (x.addonId == e.addonId) x];

  static String _path(AddonEvent e) => watchGoPath(e.meta.type, e.meta.id, from: e.addonId);

  // one whose name is blank to the eye (his Sports Streams) reads as its game
  String _titleOf(AddonEvent e) => norm(e.meta.name).isEmpty ? '${widget.g['home'] ?? ''} vs ${widget.g['away'] ?? ''}' : e.meta.name;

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
    setState(() => _starting = _path(e));
    final say = ScaffoldMessenger.maybeOf(context);
    final ok = await eventInWindow(context, widget.g, e);
    if (!ok) say?.showSnackBar(SnackBar(content: Text('${e.addonName} has nothing to play for this game yet.'), width: 460));
    if (mounted) setState(() => _starting = null);
  }

  /// Played in the page's preview (the owner, 2026-12-22, as on the TV); clicked again, or with Settings → Sports
  /// saying so, full screen. When it has nothing to play here, the full player looks further.
  Future<void> _tap(AddonEvent e, String id) async {
    final s = context.storeOnce;
    final path = _path(e);
    final now = addonPreviews.value[id]?.path;
    if (_same(e).where((x) => _path(x) == now).firstOrNull case final on? when !_over) return addonPreviewFull(id) ? null : _open(on, id);
    if (_over || s.pref(addonFullPref) == '1' || _starting == path) return _open(e, id);
    setState(() => _starting = path);
    for (final x in _same(e)) {
      final l = await addonEventLinks(s, x);
      // another was picked while this one was looked for
      if (!mounted || _for != id || _starting != path) return;
      if (l.isEmpty) continue;
      setState(() => _starting = null);
      addonGamePlaying = (g: widget.g, events: List.of(_found));
      return keepAddonPreview(id, x.addonName, l.first.url!, _path(x), meta: x.meta, streams: l);
    }
    _open(e, id);
  }

  String? _starting;

  void _open(AddonEvent e, String id) {
    if (_starting != null) setState(() => _starting = null);
    widget.onOpen();
    // straight to its best stream, full size, as on the phone and the TV (the owner, 2026-12-21);
    // when none plays, the go page opens the list to choose by hand. What it played is kept for the
    // preview, which plays it once the page is on screen again (game_addon_preview.dart).
    addonGoing = (game: id, event: e.meta.id, addon: e.addonName);
    addonGamePlaying = (g: widget.g, events: List.of(_found));
    stopAddonPreview(id);
    unawaited(context.push(_path(e)));
  }
}

/// One addon's event for the game. The one playing in the page's preview is green, outlined, with moving
/// bars, and says so; clicked again it goes full screen (the owner, 2026-12-27: he couldn't tell which was on).
class AddonEventRow extends StatelessWidget {
  const AddonEventRow(this.e, {super.key, required this.title, required this.playing, required this.starting, required this.onTap, this.autofocus = false});
  final AddonEvent e;
  final String title;
  final bool playing, starting, autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card0(
    autofocus: autofocus,
    onTap: onTap,
    color: playing ? Ink0.good.withValues(alpha: 0.14) : Ink0.panel,
    hoverColor: playing ? Ink0.good.withValues(alpha: 0.22) : null,
    edge: playing ? Ink0.good : null,
    pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    child: Row(
        children: [
          Logo0(e.meta.poster, e.meta.name, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: playing ? FontWeight.w700 : FontWeight.w500, c: playing ? Ink0.good : Ink0.text))),
                    if (playing) const Padding(padding: EdgeInsets.only(left: 8), child: PlayingBars()),
                  ],
                ),
                Text(e.addonName, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (starting) ...[
            Text('Opening', style: ts(12.5, c: Ink0.dim)),
            const SizedBox(width: 8),
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ] else if (playing) ...[
            Text('In preview', style: ts(12.5, w: FontWeight.w700, c: Ink0.good)),
            const SizedBox(width: 8),
            const Tooltip(message: 'Click again for full screen', child: Icon(Icons.fullscreen_rounded, size: 21, color: Ink0.good)),
          ] else
            const Icon(Icons.play_arrow_rounded, size: 21, color: Ink0.dim),
        ],
      ),
  );
}

/// Settings → Sports: an addon's event opens full screen at once, in place of the game's preview first.
const addonFullPref = 'sports.addon_full';

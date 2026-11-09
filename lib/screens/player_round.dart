import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0, TvStart, isTv;
import 'feed_search.dart' show gameFeedsAway;
import 'player_dock.dart';
import 'player_languages.dart' show feedLanguages, watchingGame;

// The box floats over the player, above everything, and is taken away when
// the player closes (see closeRound, called by playGame).
OverlayEntry? _entry;

// On a TV the box is a layer the remote can move into, which Back closes
// before it reaches the player. A floating entry has no place in focus's order.
Route<void>? _route;

/// Whether the box of games on now is showing.
bool get roundOpen => _entry != null || _route != null;

// Where the box was left, kept between visits so it always opens there.
const _placePref = 'player.round_at';

const _boxW = 340.0;

// How long the first feed of a picked game gets to show a picture.
const _englishAfter = Duration(seconds: 5);

// The watch on a picked game's first feed lives outside the box, so closing
// the box in those five seconds does not stop the move to English.
Timer? _fallback;
StreamSubscription<Duration>? _moved;
VoidCallback? _unlisten;

void _stopWatching() {
  _fallback?.cancel();
  unawaited(_moved?.cancel());
  _moved = null;
  _unlisten?.call();
  _unlisten = null;
}

/// The dock's key for the game's round, while a game from its page plays.
/// [onTune] switches the player to another channel, for a game picked in the
/// box, and [engine] is the player's stream, to see whether that one plays.
Widget? roundKey(BuildContext context, ValueChanged<String> onTune, Engine Function() engine) {
  if (watchingGame?.game == null) return null;
  return DockKey(Icons.format_list_numbered_rounded, 'Games on now', () => toggleRound(context, onTune, engine));
}

/// Shows or hides the box of the competition's games on now.
void toggleRound(BuildContext context, ValueChanged<String> onTune, Engine Function() engine) {
  if (roundOpen) return closeRound();
  final store = context.storeOnce;
  Widget box(BuildContext _) => StoreScope(store: store, child: _RoundBox(onTune, engine));
  if (isTv) {
    final r = RawDialogRoute<void>(pageBuilder: (c, _, _) => box(c), barrierColor: Colors.transparent, barrierLabel: 'Close games on now', transitionDuration: const Duration(milliseconds: 160));
    _route = r;
    unawaited(Navigator.of(context, rootNavigator: true).push(r).whenComplete(() {
      if (_route == r) _route = null;
    }));
    return;
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  _entry = OverlayEntry(builder: box);
  overlay.insert(_entry!);
}

void closeRound() {
  // The player closing ends the watch too; the box closing alone does not.
  if (watchingGame == null) _stopWatching();
  _entry?.remove();
  _entry = null;
  final r = _route;
  _route = null;
  if (r != null && r.isActive) r.navigator?.removeRoute(r);
}

/// Every game being played now, this one's competition first, over the picture: half
/// see-through, on the right to start with, and dragged anywhere by its top,
/// where it stays for next time.
class _RoundBox extends StatefulWidget {
  const _RoundBox(this.onTune, this.engine);
  final ValueChanged<String> onTune;
  final Engine Function() engine;
  @override
  State<_RoundBox> createState() => _RoundBoxState();
}

class _RoundBoxState extends State<_RoundBox> {
  late Offset _here;

  @override
  void initState() {
    super.initState();
    // A TV has a fixed place for it, see build.
    if (isTv) return;
    final size = WidgetsBinding.instance.platformDispatcher.views.first;
    final w = size.physicalSize.width / size.devicePixelRatio;
    final kept = (context.storeOnce.pref(_placePref) ?? '').split(',').map(double.tryParse).toList();
    final h = size.physicalSize.height / size.devicePixelRatio;
    // A place kept on a bigger screen is pulled back onto this one.
    _here = kept.length == 2 && kept.every((x) => x != null) ? Offset(kept[0]!.clamp(0.0, (w - _boxW).clamp(0.0, w)), kept[1]!.clamp(0.0, (h - 80).clamp(0.0, h))) : Offset(w - _boxW - 24, 80);
  }

  // Kept once the drag ends, not on every move.
  void _keep(DragEndDetails _) => context.storeOnce.setPref(_placePref, '${_here.dx.round()},${_here.dy.round()}');

  void _drag(DragUpdateDetails d) {
    final screen = MediaQuery.sizeOf(context);
    setState(() => _here = Offset((_here.dx + d.delta.dx).clamp(0.0, screen.width - _boxW), (_here.dy + d.delta.dy).clamp(0.0, screen.height - 80)));
  }

  String? _note;

  /// Whether the other competitions' live games are shown under this one's.
  bool _others = false;

  // Pressing another game plays its best feed, full screen as it is, and the
  // player's languages and this box follow that game from then on. Its feeds
  // are found on another isolate, so the press does not hold up the picture.
  Future<void> _open(Row0 g) async {
    final w = watchingGame;
    if (w == null || g['id'] == w.game) return;
    final s = context.storeOnce;
    final feeds = await gameFeedsAway(s, g);
    // The player closed while they were found.
    if (!mounted || watchingGame != w || g['id'] == w.game) return;
    if (feeds.isEmpty) return setState(() => _note = 'No feed found for ${gameTitle(g)}.');
    w
      ..title = gameTitle(g)
      ..feeds = feeds
      ..game = '${g['id']}';
    setState(() => _note = null);
    final first = feeds.first;
    widget.onTune(first.id);
    // No picture from the first feed in a moment: the first one in English instead.
    final langs = feedLanguages(s, feeds);
    final english = feeds.where((f) => f.id != first.id && langs[f.id] == 'en').firstOrNull;
    if (english == null) return;
    // The player keeps the last channel's picture and position while the new
    // one opens, so a picture counts only once the new one has begun: its
    // opening seen, then the picture moving after it.
    _stopWatching();
    final e = widget.engine();
    var opened = e.status.value == 'Opening';
    var moving = false;
    void status() {
      if (e.status.value == 'Opening') opened = true;
    }

    e.status.addListener(status);
    _unlisten = () => e.status.removeListener(status);
    _moved = e.player.stream.position.listen((p) {
      if (opened && p > Duration.zero && e.status.value == null) moving = true;
    });
    _fallback = Timer(_englishAfter, () {
      _stopWatching();
      if (moving) return;
      if (watchingGame?.game != '${g['id']}') return;
      if (mounted) setState(() => _note = 'The first feed did not play, so an English one is on.');
      widget.onTune(english.id);
    });
  }



  Widget _game(Row0 g, {required bool here, required bool hide}) {
    final (left, right) = sidesInOrder(g);
    final live = g['state'] == 'in';
    final show = g['state'] != 'pre' && !hide;
    final status = switch (g['state']) {
      'in' => '${g['clock'] ?? 'Live'}',
      'post' => 'FT',
      _ => clock(g['start_at'] as int),
    };
    Widget side(String k) => Row(
      children: [
        TeamCrest(g['${k}_logo'] as String?, '${g[k] ?? ''}', size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text('${g[k] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: here ? FontWeight.w600 : FontWeight.w500))),
        if (show) Text('${g['${k}_score'] ?? ''}', style: ts(14, w: FontWeight.w700)),
      ],
    );
    final box = Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: here ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Expanded(child: Column(children: [side(left), const SizedBox(height: 4), side(right)])),
          const SizedBox(width: 10),
          SizedBox(width: 44, child: Text(status, textAlign: TextAlign.right, style: ts(12, w: FontWeight.w600, c: live ? Ink0.live : Ink0.dim))),
        ],
      ),
    );
    final Widget line;
    if (isTv) {
      // The game playing is a stop too, where the remote starts and can rest.
      final key = Press0(radius: 10, onTap: here ? () {} : () => _open(g), child: box);
      line = here ? TvStart(child: key) : key;
    } else if (here) {
      line = box;
    } else {
      line = Tooltip(
        message: 'Watch this game',
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(onTap: () => _open(g), child: box)),
      );
    }
    return Padding(padding: const EdgeInsets.only(bottom: 6), child: line);
  }

  // Shows or hides the other competitions' games: a text key with the mouse,
  // a row with the usual rim on a TV.
  Widget _othersKey(int count) {
    void flip() => setState(() => _others = !_others);
    final icon = Icon(_others ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18);
    final label = Text(_others ? 'Hide other competitions' : 'Other competitions live ($count)', style: ts(13.5, w: FontWeight.w500));
    if (!isTv) return TextButton.icon(onPressed: flip, icon: icon, label: label);
    return Press0(
      radius: 10,
      onTap: flip,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9), child: Row(children: [icon, const SizedBox(width: 8), Flexible(child: label)])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final id = watchingGame?.game ?? '';
    final g = s.game(id);
    // Every game being played now, this one's competition first, each
    // competition under its name.
    final league = '${g?['league'] ?? ''}';
    final live = [for (final x in s.board().live) x];
    if (g != null && g['state'] == 'in' && !live.any((x) => x['id'] == g['id'])) live.add(g);
    final groups = <String, List<Row0>>{league: []};
    for (final x in live) {
      groups.putIfAbsent('${x['league'] ?? ''}', () => []).add(x);
    }
    groups.removeWhere((_, v) => v.isEmpty);
    final games = [for (final v in groups.values) ...v];
    final height = MediaQuery.sizeOf(context).height;
    final others = [for (final MapEntry(:key, :value) in groups.entries) if (key != league) ...value].length;
    final panel = Material(
            color: const Color(0x99141519),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              // On a TV it stays clear of the controls along the bottom.
              constraints: BoxConstraints(maxHeight: height * (isTv ? 0.62 : 0.75)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The top is the handle. A remote can't drag, and closes it with Back.
                  MouseRegion(
                    cursor: isTv ? MouseCursor.defer : SystemMouseCursors.move,
                    child: GestureDetector(
                      onPanUpdate: isTv ? null : _drag,
                      onPanEnd: isTv ? null : _keep,
                      child: Container(
                        color: const Color(0x1AFFFFFF),
                        padding: EdgeInsets.fromLTRB(14, 8, isTv ? 14 : 6, 8),
                        child: Row(
                          children: [
                            if (!isTv) ...[const Icon(Icons.drag_indicator_rounded, size: 18, color: Ink0.dim), const SizedBox(width: 6)],
                            Expanded(child: Text(league.isEmpty ? 'Live now' : league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600))),
                            if (isTv) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('Back closes', style: ts(12.5, c: Ink0.dim))) else IconButton(tooltip: 'Close', onPressed: closeRound, icon: const Icon(Icons.close_rounded, size: 18)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: games.isEmpty
                        ? Padding(padding: const EdgeInsets.all(16), child: Text('No game is being played now.', style: ts(13.5, c: Ink0.dim)))
                        : ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(10),
                            children: [
                              if (_note != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_note!, style: ts(13, c: Ink0.live))),
                              // This game's competition, then the others only when asked for.
                              for (final MapEntry(:key, :value) in groups.entries)
                                if (key == league || _others) ...[
                                  Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 6), child: Text(key, style: ts(12.5, w: FontWeight.w600, c: Ink0.dim))),
                                  for (final x in value) _game(x, here: x['id'] == id, hide: s.hideScores),
                                ],
                              if (groups.keys.any((k) => k != league)) _othersKey(others),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
    // A remote can't drag it, so on a TV it keeps to the top right: off the
    // middle of the picture, where the play is, and above the controls.
    if (isTv) return Align(alignment: Alignment.topRight, child: Padding(padding: tvSafe + const EdgeInsets.all(14), child: SizedBox(width: _boxW, child: panel)));
    return Stack(children: [Positioned(left: _here.dx, top: _here.dy, width: _boxW, child: panel)]);
  }
}

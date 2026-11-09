import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../core/brain/finder.dart';
import '../core/data/channel_data.dart';
import '../core/data/player_prefs.dart';
import '../core/device.dart' show hasWindow;
import '../core/engine.dart';
import '../core/sources/titles.dart' show languageNames, markedLanguage;
import '../core/store.dart';
import '../ui/art.dart' show GlassKey;
import '../ui/look.dart';
import '../ui/tv.dart' show Press0, TvStart, isTv;
import 'player.dart';
import 'player_dock.dart';
import 'player_remote.dart' show RemoteKey;
import 'player_round.dart';

export 'player_round.dart' show roundKey;

/// The game being watched from its page, with every feed found for it, so the
/// player can offer the same game on a channel in another language. Set by
/// [playGame] and gone once the player closes.
class WatchingGame {
  WatchingGame(this.title, this.feeds, [this.game]);

  // These change when another game is picked from the round box.
  String title;
  List<Feed> feeds;

  /// The game's id, for its round alongside.
  String? game;

  /// The channel playing when the player's close key was pressed, to go on
  /// previewing on the game's page, and its stream when that came too.
  String? backTo;
  Engine? handed;
}

WatchingGame? watchingGame;

/// Set as the player closes to the game's page, so the preview that takes
/// over starts muted. Read once.
bool _quietReturn = false;

/// Set as the player opens from the preview's full screen key: the window is
/// already full screen, which the player then knows to undo. Read once.
bool _wholeScreen = false;

/// Fills the whole screen for a player about to open, as the preview's full
/// screen key does; the player undoes it as it closes.
Future<void> fillScreenForPlayer() async {
  if (!hasWindow) return;
  _wholeScreen = true;
  await windowManager.setFullScreen(true);
}

/// Undoes [fillScreenForPlayer] when no player opened to take it.
Future<void> undoUnusedWholeScreen() async {
  if (takeWholeScreen()) await windowManager.setFullScreen(false);
}

bool takeWholeScreen() {
  final w = _wholeScreen;
  _wholeScreen = false;
  return w;
}

// The game picked in the player, and the channel to preview on its page.
String? _movedTo;
(String, String?)? _pendingPreview;

/// The game another game's player ended on, when one was picked in it. Read once.
String? takeMovedTo() {
  final m = _movedTo;
  _movedTo = null;
  return m;
}

/// The channel to preview on game [id]'s page, back from its player. Read once.
String? takePendingPreview(String id) {
  final p = _pendingPreview;
  if (p == null || p.$1 != id) return null;
  _pendingPreview = null;
  return p.$2;
}

bool takeQuietReturn() {
  final q = _quietReturn;
  _quietReturn = false;
  return q;
}

/// Plays [id] full screen from a game's page, keeping that game's feeds at
/// hand. Gives back the channel to preview when the player was closed with
/// its close key, after a moment so the full player lets go of its stream
/// first, since many accounts allow one.
///
/// With [whole], from the preview's full screen key, the player fills the
/// whole screen at once, not only the window, as pressing F in it would.
Future<String?> playGame(BuildContext c, String id, String title, List<Feed> feeds, {Engine? warm, bool whole = false, String? game, ChannelView? within}) async {
  final w = watchingGame = WatchingGame(title, List.of(feeds), game);
  if (whole && hasWindow) {
    _wholeScreen = true;
    await windowManager.setFullScreen(true);
    if (!c.mounted) return null;
  }
  try {
    await playChannel(c, id, warm: warm, within: within);
  } finally {
    watchingGame = null;
    closeRound();
  }
  // A player that never opened leaves the window as it was.
  if (takeWholeScreen()) await windowManager.setFullScreen(false);
  final back = w.backTo;
  // Another game was picked in the player: its page is the one to go back to.
  final now = w.game;
  if (now != null && now != game) {
    _movedTo = now;
    _pendingPreview = (now, back);
  }
  if (back == null) return null;
  _quietReturn = true;
  final e = w.handed;
  if (e == null) {
    // No stream came back, so the preview opens its own once the player lets go.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return back;
  }
  _handedBack = (back, e);
  // A preview that does not take it, the page having closed, say, frees it.
  Timer(const Duration(seconds: 5), () {
    if (_handedBack?.$2 == e) {
      _handedBack = null;
      unawaited(e.dispose());
    }
  });
  return back;
}

/// Leaves the player. Opened from a game's page, the channel goes on there in
/// the preview's place, not in a pop-out. [playing], the player's stream, is
/// handed to that preview as it is, so the picture carries on with no new
/// connection. True when it was taken, so the player does not close it.
bool closePlayer(BuildContext context, String? current, Engine? playing) {
  final g = watchingGame;
  g?.backTo = current;
  // On a TV the games box is a layer of its own over the player, so it goes first.
  closeRound();
  Navigator.of(context).pop();
  if (g == null || current == null || playing == null || playing.current == null) return false;
  playing.fallback = null;
  g.handed = playing;
  return true;
}

/// The stream the full player handed back for [id], for the preview to carry
/// on with. Read once; one nobody takes soon is closed.
Engine? takeHandedBack(String id) {
  final h = _handedBack;
  if (h == null || h.$1 != id) return null;
  _handedBack = null;
  return h.$2;
}

(String, Engine)? _handedBack;

/// The player's close key, top right, while a game from its page plays: back
/// to the page, where the channel goes on as a muted preview. [leave] is the
/// player's own way out, which hands its stream back.
Widget? closeKey(VoidCallback leave) {
  if (watchingGame == null) return null;
  return GlassKey(Icons.close_rounded, tip: 'Close, and keep it as the preview', onTap: leave);
}

// Groups often name a country rather than a language.
const _countryLanguage = {
  'spain': 'es', 'espana': 'es', 'mexico': 'es', 'argentina': 'es', 'colombia': 'es', 'chile': 'es', 'peru': 'es', 'latin': 'es',
  'france': 'fr', 'germany': 'de', 'deutschland': 'de', 'austria': 'de', 'italy': 'it', 'italia': 'it', 'portugal': 'pt', 'brazil': 'pt', 'brasil': 'pt',
  'netherlands': 'nl', 'holland': 'nl', 'sweden': 'sv', 'norway': 'no', 'denmark': 'da', 'finland': 'fi', 'poland': 'pl', 'turkey': 'tr', 'greece': 'el',
  'romania': 'ro', 'hungary': 'hu', 'russia': 'ru', 'ukraine': 'uk', 'arabic': 'ar', 'arab': 'ar', 'england': 'en', 'canada': 'en', 'australia': 'en', 'ireland': 'en',
};

final _word = RegExp(r'\p{L}+', unicode: true);

String? _countryOf(String? group) {
  for (final m in _word.allMatches(group ?? '')) {
    final code = _countryLanguage[m[0]!.toLowerCase()];
    if (code != null) return code;
  }
  return null;
}

/// The language of a feed, as a code from [languageNames]: what its title marks,
/// then the provider's own name for it, then its group. Null when none say.
String? feedLanguage(String title, {String? name, String? group}) {
  for (final l in contentLanguages) {
    if (feedInLanguage(title, l)) return l.code;
  }
  for (final n in [title, ?name, ?group]) {
    final code = markedLanguage(n);
    if (code != null) return code;
  }
  return _countryOf(group);
}

/// One line per feed, named by its language and, for a channel found from
/// who shows the competition on TV, its country. A name is numbered when it
/// has more than one feed. Names keep the order the feeds were ranked in, and
/// feeds that say no language come last. [sub] is the channel, for the ones
/// found from TV, so ESPN 2 and ESPN 3 can be told apart.
List<({Feed feed, String label, String? sub, String group})> languageRows(List<Feed> feeds, Map<String, String?> langs, [Map<String, String> countries = const {}]) {
  final by = <String, List<Feed>>{};
  String name(String code) => languageNames[code] ?? code.toUpperCase();
  for (final f in feeds) {
    final code = langs[f.id];
    final where = countries[f.id];
    by.putIfAbsent(code == null ? '' : [name(code), ?where].join(' · '), () => []).add(f);
  }
  final unknown = by.remove('');
  // English first and Spanish second, as the owner asked; the rest as ranked.
  for (final first in ['Spanish', 'English']) {
    final keys = by.keys.where((k) => k == first || k.startsWith('$first · ')).toList();
    final moved = {for (final k in keys) k: by.remove(k)!};
    final rest = Map.of(by);
    by
      ..clear()
      ..addAll(moved)
      ..addAll(rest);
  }
  if (unknown != null) by['Unknown language'] = unknown;
  return [
    for (final MapEntry(:key, :value) in by.entries)
      for (final (i, f) in value.indexed) (feed: f, label: value.length > 1 ? '$key ${i + 1}' : key, sub: countries.containsKey(f.id) ? f.title : null, group: key),
  ];
}

/// The language of each feed, read with the provider's name and group for it.
Map<String, String?> feedLanguages(Store s, List<Feed> feeds) {
  final rows = {for (final r in s.channelRows([for (final f in feeds) f.id])) r['id']: r};
  return {
    for (final f in feeds)
      f.id: feedLanguage(f.title, name: rows[f.id]?['name'] as String?, group: rows[f.id]?['group_name'] as String?),
  };
}

/// The dock's language key, shown only while a game from the Sports page plays
/// and it has more than one feed. Null otherwise.
Widget? languageKey(BuildContext context, String? current, ValueChanged<String> onTune) {
  final g = watchingGame;
  if (current == null || g == null || g.feeds.length < 2 || !g.feeds.any((f) => f.id == current)) return null;
  return DockKey(Icons.translate_rounded, 'Same game in another language', () => showLanguages(context, g, current, onTune));
}

/// The same game's two keys for the TV controls, named in words: Languages
/// and Games on now. Empty unless a game from its page plays.
List<Widget> gameRemoteKeys(BuildContext context, String? current, ValueChanged<String> onTune, Engine Function() engine) {
  final g = watchingGame;
  if (current == null || g == null) return const [];
  return [
    if (g.feeds.length >= 2 && g.feeds.any((f) => f.id == current)) RemoteKey(Icons.translate_rounded, 'Languages', () => showLanguages(context, g, current, onTune)),
    if (g.game != null) RemoteKey(Icons.format_list_numbered_rounded, 'Games on now', () => toggleRound(context, onTune, engine)),
  ];
}

/// The languages down the right side of the player, over a lightly dimmed
/// picture. It stays open on a pick, so a channel that does not play can be
/// left for another at once; a press outside it, Esc or its close key shut it.
/// The box of games on now closes as it opens.
Future<void> showLanguages(BuildContext context, WatchingGame g, String current, ValueChanged<String> onTune) {
  // The games box sits where this panel goes, and would keep it from being used.
  closeRound();
  return showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close languages',
  barrierColor: const Color(0x33000000),
  transitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (_, _, _) => Align(
    alignment: Alignment.centerRight,
    child: LanguagesPanel(title: g.title, feeds: g.feeds, current: current, onTune: onTune),
  ),
  transitionBuilder: (_, a, _, child) => SlideTransition(
    position: Tween(begin: const Offset(0.25, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
    child: FadeTransition(opacity: a, child: child),
  ),
  );
}

/// The game's feeds, each named by its language. Pressing one switches to it
/// and marks it, with the panel left open.
class LanguagesPanel extends StatefulWidget {
  const LanguagesPanel({super.key, required this.title, required this.feeds, required this.current, required this.onTune});
  final String title;
  final List<Feed> feeds;
  final String current;
  final ValueChanged<String> onTune;
  @override
  State<LanguagesPanel> createState() => _LanguagesPanelState();
}

class _LanguagesPanelState extends State<LanguagesPanel> {
  late String _current = widget.current;
  late final _rows = languageRows(widget.feeds, feedLanguages(context.storeOnce, widget.feeds));

  // One line per language; pressing one opens its channels. The playing one's
  // language starts open.
  late final _open = <String>{for (final r in _rows) if (r.feed.id == widget.current) r.group};

  void _pick(String id) {
    setState(() => _current = id);
    widget.onTune(id);
  }

  // A press with the mouse, or on a TV a stop for the remote with the same rim
  // as everything else, since an InkWell's own focus barely shows across a room.
  Widget _press(VoidCallback? onTap, Widget child) => isTv ? Press0(radius: 10, onTap: onTap ?? () {}, child: child) : InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: child);

  Widget _language(String group, List<({Feed feed, String label, String? sub, String group})> rows) {
    final open = _open.contains(group);
    final here = rows.any((r) => r.feed.id == _current);
    return _press(
      () => setState(() => open ? _open.remove(group) : _open.add(group)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Icon(Icons.translate_rounded, size: 18, color: here ? context.accent : Ink0.dim),
            const SizedBox(width: 12),
            Expanded(child: Text(group, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, w: FontWeight.w600))),
            Text(rows.length == 1 ? '1 channel' : '${rows.length} channels', style: ts(13, c: Ink0.dim)),
            const SizedBox(width: 8),
            Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: Ink0.dim),
          ],
        ),
      ),
    );
  }

  Widget _row(({Feed feed, String label, String? sub, String group}) r) {
    final on = r.feed.id == _current;
    final line = Tooltip(
      message: r.feed.title,
      waitDuration: const Duration(milliseconds: 500),
      // On a TV the playing one stays a stop, so focus starts there and is not
      // lost when a pick makes another the playing one.
      child: _press(
        on ? null : () => _pick(r.feed.id),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: on ? Ink0.raised : null, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: on ? FontWeight.w600 : FontWeight.w500)),
                    Text(r.sub ?? r.feed.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
                  ],
                ),
              ),
              if (r.feed.quality != null) ...[const SizedBox(width: 10), Text(r.feed.quality!, style: ts(13, c: Ink0.dim))],
              const SizedBox(width: 10),
              Icon(on ? Icons.check_rounded : Icons.play_arrow_rounded, size: 19, color: on ? context.accent : Ink0.dim),
            ],
          ),
        ),
      ),
    );
    final row = Padding(padding: const EdgeInsets.only(left: 22), child: line);
    return on ? TvStart(child: row) : row;
  }

  List<Widget> _lines() {
    final groups = <String, List<({Feed feed, String label, String? sub, String group})>>{};
    for (final r in _rows) {
      groups.putIfAbsent(r.group, () => []).add(r);
    }
    return [
      for (final MapEntry(:key, :value) in groups.entries) ...[
        _language(key, value),
        if (_open.contains(key)) for (final r in value) _row(r),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xF21A1B22),
    child: SizedBox(
      // A TV keeps its words clear of the set's edges, so the panel is that much wider.
      width: isTv ? 400 + tvSafe.right : 400,
      height: double.infinity,
      child: SafeArea(
        child: Padding(
          padding: isTv ? EdgeInsets.fromLTRB(20, tvSafe.top, 12 + tvSafe.right, tvSafe.bottom) : const EdgeInsets.fromLTRB(20, 20, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Other languages', style: ts(21, w: FontWeight.w600))),
                  // A remote closes it with Back, and a key here would only be one more stop.
                  if (!isTv) IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, size: 20)),
                ],
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text('${widget.title} on other channels. Open a language to see its channels, and pick one to switch. This stays open, so another can be tried at once.${isTv ? ' Back closes it.' : ''}', style: ts(13.5, c: Ink0.dim)),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(right: 8),
                  children: _lines(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

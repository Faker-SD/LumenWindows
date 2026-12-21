import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../ui/look.dart';
import 'feed_title.dart';
import 'player_languages.dart' show feedLanguages;

/// A game's channels down the right of its page, as on Lumen's TV (the owner, 2026-12-05): every channel in one
/// list under CHANNELS, no Best feed card on top; keys to sort them, keep one language, look again, and show the
/// addons' events for the game.
class GameChannels extends StatefulWidget {
  const GameChannels({super.key, required this.feeds, required this.row, required this.onRecheck, required this.addons, required this.search, required this.removed, this.none, this.finding = false, this.home = '', this.away = ''});

  /// The two sides, to put the game's own streams first under THIS GAME.
  final String home, away;
  final List<Feed> feeds;
  final Widget Function(Feed f, List<Feed> order) row;
  final VoidCallback onRecheck;
  final Widget addons;
  final Widget search;
  final Widget removed;
  final bool finding;

  /// What shows when no channel carries the game (game_feeds.dart).
  final Widget? none;

  @override
  State<GameChannels> createState() => _GameChannelsState();
}

enum _Sort { best, name, language }

class _GameChannelsState extends State<GameChannels> {
  _Sort _sort = _Sort.best;
  String? _lang;
  // open from the start, and asked as the page opens: the owner watches the add-ons more than the channels (2026-12-20)
  bool _addons = true;

  Widget _key(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Padding(
    padding: const EdgeInsets.only(right: 8, bottom: 8),
    child: Card0(
      onTap: onTap,
      radius: 18,
      color: on ? const Color(0x2EFF6A3D) : Ink0.panel,
      edge: on ? const Color(0xFFFF6A3D) : null,
      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 16), const SizedBox(width: 6), Text(label, style: ts(12.5, w: FontWeight.w700))],
      ),
    ),
  );

  Widget _head(String t, int n) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
    child: Row(
      children: [
        Text(t, style: ts(12, w: FontWeight.w900, c: const Color(0xFFFF6A3D)).copyWith(letterSpacing: 1.4)),
        const SizedBox(width: 8),
        Text('$n', style: ts(12, w: FontWeight.w700, c: Ink0.faint)),
      ],
    ),
  );

  Future<T?> _menu<T>(BuildContext c, Map<T, String> items) {
    final box = c.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height));
    return showMenu<T>(
      context: c,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [for (final e in items.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
    );
  }

  @override
  Widget build(BuildContext context) {
    final langs = feedLanguages(context.storeOnce, widget.feeds);
    final names = {for (final l in langs.values) ?l}.toList()..sort();
    if (_lang != null && !names.contains(_lang)) _lang = null;
    var list = [for (final f in widget.feeds) if (_lang == null || langs[f.id] == _lang) f];
    if (_sort == _Sort.name) list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    if (_sort == _Sort.language) {
      list = [for (final l in [...names, null]) ...list.where((f) => langs[f.id] == l)];
    }
    const sortName = {_Sort.best: 'Best first', _Sort.name: 'A–Z', _Sort.language: 'By language'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        if (widget.feeds.isEmpty) _head('CHANNELS', 0),
        Wrap(
          children: [
            Builder(
              builder: (c) => _key(Icons.sort_rounded, sortName[_sort]!, () async {
                final got = await _menu(c, sortName);
                if (got != null) setState(() => _sort = got);
              }),
            ),
            if (names.length > 1)
              Builder(
                builder: (c) => _key(Icons.translate_rounded, _lang ?? 'Languages', on: _lang != null, () async {
                  final got = await _menu<String>(c, {'': 'All languages', for (final l in names) l: l});
                  if (got != null) setState(() => _lang = got.isEmpty ? null : got);
                }),
              ),
            _key(Icons.refresh_rounded, 'Recheck', widget.onRecheck),
            _key(Icons.extension_rounded, 'Add-on', on: _addons, () => setState(() => _addons = !_addons)),
          ],
        ),
        Offstage(offstage: !_addons, child: widget.addons),
        const SizedBox(height: 4),
        if (widget.feeds.isEmpty && !widget.finding && widget.none != null)
          widget.none!
        else if (widget.feeds.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(widget.finding ? 'Finding channels for this game.' : 'None of your channels carries this game yet.', style: ts(14, c: Ink0.dim))),
        // two groups, as the phone's (the owner, 2026-12-06): the game's own streams, then the channels
        ...(() {
          final shown = list.take(40).toList();
          final game = [for (final f in shown) if (isGameFeed(f.title, widget.home, widget.away)) f];
          final chans = [for (final f in shown) if (!game.contains(f)) f];
          return [
            if (game.isNotEmpty) ...[_head('THIS GAME', game.length), for (final f in game) widget.row(f, list)],
            if (chans.isNotEmpty) ...[_head('CHANNELS', chans.length), for (final f in chans) widget.row(f, list)],
          ];
        })(),
        widget.search,
        widget.removed,
      ],
    );
  }
}

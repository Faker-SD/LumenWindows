import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/addons/stremio.dart';
import '../core/addons/watch_collections.dart';
import '../core/addons/watch_rows.dart';
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../core/data/watch_library_data.dart';
import '../core/data/watch_progress_data.dart';
import '../core/db.dart' show Row0;
import '../core/store.dart';
import '../core/sync/lumen_sync.dart' show lumenHomePref;
import '../ui/look.dart';
import '../ui/shelf.dart';
import 'live_countries_row.dart';
import 'lumen_home_parts.dart';
import 'sports_board_edit.dart' show boardSportOrder;
import 'watch/watch_collections_view.dart' show WatchCollectionRow;
import 'watch/watch_continue.dart' show WatchContinueRow;
import 'watch/watch_go.dart' show watchOpenTitle;
import 'watch/watch_home_rows.dart' show WatchPoster, WatchRowView;
import 'watch/watch_hover.dart' show WatchHoverHost;

// Home as Lumen's own on the phone (the owner's ask, 2026-12-02): what's popular
// large and turning by itself, Continue watching, My list, today's games, then
// the top ten movies and series. Vesper's Home stays in the code, unused here.

/// Lumen's colours, as the phone's: all black, and its orange.
Color get lumenOrange => accentNow;
const _ground = Color(0xFF000000);

class LumenHome extends StatefulWidget {
  const LumenHome({super.key});
  @override
  State<LumenHome> createState() => _LumenHomeState();
}

class _LumenHomeState extends State<LumenHome> {
  List<MetaPreview> _movies = const [], _series = const [];
  List<WatchRow> _all = const [];
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    // after the first frame: loading the rows can tell the Store something changed
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rows();
    });
  }

  void _rows() {
    if (_asked) return;
    _asked = true;
    context.storeOnce.loadHomeRows((rows) {
      if (!mounted) return;
      List<MetaPreview> first(String type) {
        for (final r in rows) {
          if (r.catalog.type == type && r.items.isNotEmpty) return r.items;
        }
        return const [];
      }

      _all = List.of(rows);
      final m = first('movie'), s = first('series');
      setState(() {
        _movies = m;
        _series = s;
      });
    });
  }

  /// The account's Home layout: its order (the phone's built-in rows any it leaves out, last), the rows off,
  /// and the names given; null when the account brought none.
  static (List<String>, Set<String>, Map)? _lumenHome(Store s) {
    final raw = s.pref(lumenHomePref);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map;
      final order = [for (final x in (j['order'] as List? ?? const [])) '$x'];
      const builtIn = ['continue', 'mylist', 'games', 'teams', 'live', 'top_movies', 'top_series'];
      if (order.isEmpty) return null;
      return ([...order, ...builtIn.where((b) => !order.contains(b))], {for (final x in (j['off'] as List? ?? const [])) '$x'}, j['names'] is Map ? j['names'] as Map : const {});
    } on Object {
      return null;
    }
  }

  Widget _myList(String title, List<MetaPreview> saved) => Shelf(
    title,
    count: saved.length,
    itemWidth: 150,
    height: 225 + 48,
    item: (c, i) => WatchPoster(saved[i], size: const Size(150, 225), named: true, onTap: () => watchOpenTitle(c, saved[i].type, saved[i].id)),
  );

  List<Widget> _games(List<Row0> games, String title) => [
    _heading(title.isNotEmpty ? title : (games.any((g) => g['state'] == 'in') ? 'Live now' : games.every((g) => g['state'] == 'post') ? 'Today\'s results' : 'Today\'s games'), more: () => context.go('/sports')),
    SizedBox(
      height: LumenGameCard.heightOf(context),
      child: dragRow(ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter),
        itemCount: games.length,
        separatorBuilder: (_, _) => const SizedBox(width: Shelf.gap),
        itemBuilder: (_, i) => SizedBox(width: LumenGameCard.width, child: LumenGameCard(games[i])),
      )),
    ),
  ];

  static Widget _heading(String s, {VoidCallback? more}) => Padding(
    padding: const EdgeInsets.fromLTRB(Shelf.gutter, 26, Shelf.gutter, 12),
    child: GestureDetector(
      onTap: more,
      child: MouseRegion(
        cursor: more == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: Row(
          children: [
            Text(s, style: ts(21, w: FontWeight.w800)),
            if (more != null) const Icon(Icons.chevron_right_rounded, size: 26, color: Ink0.text),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final going = s.continueWatching();
    final saved = s.watchLibrary();
    // in the owner's order of sports, then each sport's leagues, as on Sports (soccer first came last: 2026-12-02)
    final p = SportsPrefs(s);
    // only the sports and competitions turned on in Sports (the owner, 2026-12-08: NCAAM showed though off)
    final offSports = s.hiddenSports.toSet();
    final games = inSportOrder([
      ...s.sportsShelf(limit: 60, keep: (g) => !offSports.contains(g['sport']) && s.leagueChosen('${g['league'] ?? ''}')),
    // the sports in the order Sports shows them, its bar and board (the owner, 2026-12-22: Soccer first there, NBA first here)
    ], boardSportOrder(s), p.leagueOrder).take(20).toList();
    final slides = <MetaPreview>[
      for (var k = 0; k < 6; k++) ...[
        if (k < _movies.length) _movies[k],
        if (k < _series.length) _series[k],
      ],
    ];
    // The phone's and the TV's Home, when the account brought it: its order, the rows off, their names,
    // and the rows brought over from Movies (a collection, or an addon's list).
    final lumen = _lumenHome(s);
    if (lumen != null) {
      final (order, off, names) = lumen;
      String name(String k, String d) => (names[k] is String && (names[k] as String).isNotEmpty) ? names[k] as String : d;
      var gamesDone = false;
      final parts = <Widget>[LumenSpot(films: slides, games: games)];
      const sportKeys = ['games', 'live', 'teams', 'sports_today'];
      // Sports always shows (the owner, 2026-12-22): after Continue watching when the layout has it off or none
      final at = order.indexOf('continue') + 1;
      final withGames = order.any((k) => sportKeys.contains(k) && !off.contains(k)) ? order : [...order.take(at), 'sports!', ...order.skip(at)];
      for (final k in withGames) {
        if (off.contains(k)) continue;
        switch (k) {
          case 'continue' when going.isNotEmpty && s.continueShown:
            parts.add(Padding(padding: const EdgeInsets.only(top: 26), child: WatchContinueRow(items: going, side: Shelf.gutter, wide: true)));
          case 'mylist' when saved.isNotEmpty:
            parts.add(_myList(name(k, 'My list'), saved));
          case 'games' || 'live' || 'teams' || 'sports_today' || 'sports!' when games.isNotEmpty && !gamesDone:
            gamesDone = true;
            parts.addAll(_games(games, name(k, '')));
          case 'top_movies' when _movies.isNotEmpty:
            parts.add(_TopTen(name(k, 'Top 10 movies'), _movies));
          case 'top_series' when _series.isNotEmpty:
            parts.add(_TopTen(name(k, 'Top 10 series'), _series));
          // Browse by Country, as on the phone (the owner, 2026-12-22)
          case 'countries':
            parts.add(LiveCountriesRow(title: name(k, '').isEmpty ? null : name(k, '')));
          default:
            if (k.startsWith('col:')) {
              final c = s.watchCollections.where((c) => c.id == k.substring(4)).firstOrNull;
              if (c != null) parts.add(Padding(padding: const EdgeInsets.only(top: 26), child: WatchCollectionRow(collection: c, side: Shelf.gutter)));
            } else if (k.startsWith('cat:')) {
              final bits = k.substring(4).split('|');
              if (bits.length < 3) continue;
              final row = _all.where((r) => r.catalog.type == bits[bits.length - 2] && r.catalog.id == bits.last && r.items.isNotEmpty).firstOrNull;
              if (row == null) continue;
              final shown = WatchRow(addonId: row.addonId, addonName: row.addonName, catalog: row.catalog, items: row.items, rename: name(k, row.rename ?? ''));
              parts.add(
                Padding(
                  padding: const EdgeInsets.only(top: 26),
                  child: WatchRowView(row: shown, items: row.items, side: Shelf.gutter, onOpen: (m) => watchOpenTitle(context, m.type, m.id)),
                ),
              );
            }
        }
      }
      // films and shows play a moment of themselves under the mouse, as on Movies (the owner, 2026-12-02)
      return ColoredBox(
        color: _ground,
        child: WatchHoverHost(
          onOpen: (m) => watchOpenTitle(context, m.type, m.id),
          child: ListView(padding: const EdgeInsets.only(bottom: 120), children: parts),
        ),
      );
    }
    return ColoredBox(
      color: _ground,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          LumenSpot(films: slides, games: games),
          if (going.isNotEmpty && s.continueShown) Padding(padding: const EdgeInsets.only(top: 26), child: WatchContinueRow(items: going, side: Shelf.gutter, wide: true)),
          // to start: Continue watching, the games (on now, else today's results), a films row, then the rest (the owner, 2026-12-21)
          if (games.isNotEmpty) ...[
            _heading(games.any((g) => g['state'] == 'in') ? 'Live now' : games.every((g) => g['state'] == 'post') ? 'Today\'s results' : 'Today\'s games', more: () => context.go('/sports')),
            SizedBox(
              height: LumenGameCard.heightOf(context),
              child: dragRow(ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter),
                itemCount: games.length,
                separatorBuilder: (_, _) => const SizedBox(width: Shelf.gap),
                itemBuilder: (_, i) => SizedBox(width: LumenGameCard.width, child: LumenGameCard(games[i])),
              )),
            ),
          ],
          if (_movies.isNotEmpty) _TopTen('Top 10 movies', _movies),
          if (saved.isNotEmpty)
            Shelf(
              'My list',
              count: saved.length,
              itemWidth: 150,
              height: 225 + 48,
              item: (c, i) => WatchPoster(saved[i], size: const Size(150, 225), named: true, onTap: () => watchOpenTitle(c, saved[i].type, saved[i].id)),
            ),
          if (_series.isNotEmpty) _TopTen('Top 10 series', _series),
        ],
      ),
    );
  }
}

/// The first ten, each with its place large beside it, as the phone's.
class _TopTen extends StatelessWidget {
  const _TopTen(this.title, this.items);
  final String title;
  final List<MetaPreview> items;
  @override
  Widget build(BuildContext context) {
    final l = items.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LumenHomeState._heading(title),
        SizedBox(
          height: 230,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter - 8),
            itemCount: l.length,
            itemBuilder: (c, k) => SizedBox(
              width: 200,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    bottom: -16,
                    child: Text(
                      '${k + 1}',
                      style: TextStyle(
                        fontSize: 140,
                        fontWeight: FontWeight.w900,
                        height: 1,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 3
                          ..color = Colors.white54,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    top: 0,
                    child: WatchPoster(l[k], size: const Size(136, 204), onTap: () => watchOpenTitle(c, l[k].type, l[k].id)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}


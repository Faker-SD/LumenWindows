import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sports_board_sort.dart';
import 'addon_multi_keys.dart';
import '../core/brain/teams.dart' show leagueList;
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart';
import '../core/data/team_colors.dart';
import '../core/data/sports_layout_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'sports_look_key.dart';
import '../core/device.dart' show isTv;
import 'sports.dart' show SportsScreen;
import 'game_card.dart';
import 'match_table.dart';
import 'sports_board_side.dart';
import 'sports_board_card.dart';
import 'sports_row_card.dart';
import 'sports_board_drag.dart';
import 'sports_board_edit.dart';
import 'sports_fold.dart' show leagueBadge;
import 'sports_days.dart';

export 'sports_board_card.dart';

/// Which Sports a person sees: the classic page, or the board as on Lumen's TV and phone.
const sportsLookPref = 'sports.look';

/// The Sports tab: the board when chosen (not on a TV), else the classic page, one press apart.
class SportsTab extends StatelessWidget {
  const SportsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // the board unless the classic page was chosen: what someone new sees (the owner, 2026-12-21)
    if (!isTv && s.pref(sportsLookPref) != 'classic') return SportsBoard(onClassic: () => s.setPref(sportsLookPref, 'classic'));
    return const SportsScreen();
  }
}

/// Sports as Lumen's TV and phone have it (the owner, 2026-12-05): My Sports, All Events and Tables; the
/// days; the sports in the owner's order; each game a card in its teams' colours fading across. On the right,
/// the game picked: large, a preview of it, where it's on and its table. A click picks a game, a double click
/// (or Watch) opens its page, with the preview, the channels and the addons' events.
class SportsBoard extends StatefulWidget {
  const SportsBoard({super.key, required this.onClassic});
  final VoidCallback onClassic;
  @override
  State<SportsBoard> createState() => _SportsBoardState();
}

const _orange = Color(0xFFFF6A3D);

class _SportsBoardState extends State<SportsBoard> {
  /// 0 My Sports, 1 All Events, 2 Tables.
  int _mode = 1;
  // Today to begin with: the board has no All of days (the owner, 2026-12-06)
  DateTime? _day = dayOnly(DateTime.now());
  bool _dayLoading = false;
  String? _sport;
  String? _picked;
  String? _tableLeague;

  Future<void> _pickDay(DateTime? d) async {
    final fetch = d != null && dayNeedsFetch(d);
    setState(() {
      _day = d;
      _dayLoading = fetch;
    });
    if (!fetch) return;
    await context.storeOnce.refreshScores(from: d);
    if (mounted && _day == d) setState(() => _dayLoading = false);
  }

  Widget _chip(String label, bool on, VoidCallback tap, {IconData? icon, int count = 0, bool plain = false}) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Card0(
      onTap: tap,
      radius: 20,
      color: on && !plain ? _orange : Colors.transparent,
      edge: on ? _orange : Ink0.line,
      pad: EdgeInsets.symmetric(horizontal: plain ? 12 : 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: on && !plain ? Colors.white : Ink0.dim), const SizedBox(width: 6)],
          Text(label, style: ts(13.5, w: on ? FontWeight.w800 : FontWeight.w600, c: on && !plain ? Colors.white : (on ? _orange : Ink0.text))),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: Ink0.live, borderRadius: BorderRadius.circular(10)),
              child: Text('$count', style: ts(11, w: FontWeight.w800)),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final p = SportsPrefs(s);
    final today = dayOnly(DateTime.now());
    final b = (_day == null ? s.board() : s.dayBoard(_day!)).without(p.hiddenSports, p.hiddenLeagues);
    final all = [...b.live, ...b.later, ...b.finished, ...b.soon];
    final sports = [for (final x in boardSportOrder(s)) if (all.any((g) => g['sport'] == x)) x];
    if (_sport != null && !sports.contains(_sport)) _sport = null;
    // the owner's order: his sports, then each one's leagues, then the time
    final leagueRank = <String, int>{};
    for (final sp in sports) {
      final usual = <String>[for (final g in all) if (g['sport'] == sp) '${g['league'] ?? ''}'];
      for (final (i, l) in p.leagueOrder(sp, usual.toSet().toList()).indexed) {
        leagueRank['$sp|$l'] = i;
      }
    }
    int byOrder(Row0 a, Row0 c) {
      final sa = sports.indexOf('${a['sport']}'), sc = sports.indexOf('${c['sport']}');
      if (sa != sc) return sa - sc;
      final la = leagueRank['${a['sport']}|${a['league']}'] ?? 999, lc = leagueRank['${c['sport']}|${c['league']}'] ?? 999;
      if (la != lc) return la - lc;
      return ((a['start_at'] as int?) ?? 0).compareTo((c['start_at'] as int?) ?? 0);
    }

    final his = <String>{...p.followed};
    final chosen = boardSorter(boardSort(s), byOrder, (g) => gameKeys(g).any(his.contains));
    // a team followed: its games first, whatever the sort (the owner, 2026-12-07: My Sports taken off)
    bool mine(Row0 g) => gameKeys(g).any(his.contains);
    int sorter(Row0 a, Row0 b) => mine(a) != mine(b) ? (mine(a) ? -1 : 1) : chosen(a, b);
    bool keep(Row0 g) => (_sport == null || g['sport'] == _sport) && (_mode != 0 || gameKeys(g).any(p.followed.contains));
    final live = b.live.where(keep).toList()..sort(sorter);
    // All: what's on and what's over today, nothing still to come; that's under Today and the days after
    // (the owner, 2026-12-05)
    final midnight = DateTime(today.year, today.month, today.day).millisecondsSinceEpoch ~/ 1000;
    final later = _day == null ? <Row0>[] : ([...b.later, ...b.soon].where(keep).toList()..sort(sorter));
    final over = b.finished.where((g) => keep(g) && (_day != null || ((g['start_at'] as int?) ?? 0) >= midnight)).toList()..sort(sorter);
    final shown = [...live, ...later, ...over];
    final pick = shown.where((g) => g['id'] == _picked).firstOrNull ?? shown.firstOrNull;
    final leagues = {for (final g in all) '${g['league'] ?? ''}'}..remove('');
    _want({for (final g in shown) '${g['league'] ?? ''}'}..remove(''));
    final colors = <String, String>{
      for (final m in _colors.values) ...m,
      for (final g in all) ...{
        if (g['home_color'] != null) '${g['home']}': '${g['home_color']}',
        if (g['away_color'] != null) '${g['away']}': '${g['away_color']}',
      },
    };

    _order = shown;
    final cols = s.pref(_colsPref) == '2' ? 2 : 1;
    Widget games(List<Row0> l) => cols == 1
        ? Column(children: [for (final g in l) _card(g, g == pick, colors)])
        : Column(
            children: [
              for (var i = 0; i < l.length; i += 2)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _card(l[i], l[i] == pick, colors, narrow: true)),
                    const SizedBox(width: 12),
                    Expanded(child: i + 1 < l.length ? _card(l[i + 1], l[i + 1] == pick, colors, narrow: true) : const SizedBox()),
                  ],
                ),
            ],
          );
    final left = ListView(
      controller: _list,
      padding: const EdgeInsets.fromLTRB(28, 4, 12, 40),
      children: [
        Row(
          children: [
            Text('Sports', style: titleStyle),
            const Spacer(),
            // Multi for the addons' games, as the phone's (the owner, 2026-12-06)
            AddonMultiKey(before: () => setState(() => _previewId = null)),
            const SizedBox(width: 6),
            // every look behind one key (the owner, 2026-12-08)
            const SportsLookKey(),
            const SizedBox(width: 6),
            const RefreshScoresKey(),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          runSpacing: 8,
          children: [
            _chip('All Events', _mode == 1, () => setState(() => _mode = 1), icon: Icons.calendar_today_rounded, count: b.live.length),
            _chip('Tables', _mode == 2, () => setState(() => _mode = 2), icon: Icons.emoji_events_outlined),
          ],
        ),
        // a table has nothing to do with the day: no days over it (the owner, 2026-12-21)
        if (_mode != 2) ...[
          const SizedBox(height: 10),
          DayBar(value: _day, withAll: false, onPick: _pickDay),
        ],
        const SizedBox(height: 8),
        Wrap(
          runSpacing: 8,
          children: [
            _chip('All', _sport == null, () => setState(() => _sport = null)),
            for (final sp in sports)
              Builder(
                builder: (c) => GestureDetector(
                  onSecondaryTapUp: (d) => _sportMenu(c, sp, d.globalPosition),
                  onLongPressStart: (d) => _sportMenu(c, sp, d.globalPosition),
                  child: _chip(sp, _sport == sp, () => setState(() => _sport = sp), icon: sportIcon(sp)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Card0(
                onTap: () => showBoardLeagues(context),
                radius: 14,
                pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Expanded(child: Text('Showing ${leagues.length} leagues', style: ts(13, c: Ink0.dim))),
                    Text('Edit League List ›', style: ts(13, w: FontWeight.w800, c: const Color(0xFF5CC8FF))),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Sort, as the phone's and the TV's (the owner, 2026-12-07)
            BoardSortKey(store: s, changed: () => setState(() {})),
          ],
        ),
        if (_dayLoading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_mode == 2)
          ..._tables(leagues, today)
        else ...[
          if (live.isNotEmpty) _head('LIVE NOW', live.length, dot: true),
          games(live),
          if (later.isNotEmpty) _head(_day == null || _day == today ? 'LATER' : 'GAMES', later.length),
          games(later),
          if (over.isNotEmpty) _head('FINISHED', over.length),
          games(over),
          if (shown.isEmpty && !_dayLoading)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Text(_mode == 0 ? 'None of your teams plays this day. Follow a team from one of its games.' : 'No games here.', style: ts(14, c: Ink0.dim)),
            ),
        ],
      ],
    );
    final dragLeft = ScrollConfiguration(
      // the list taken with the mouse and pulled, as well as the wheel (the owner, 2026-12-05)
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad}),
      child: Focus(autofocus: true, onKeyEvent: _key, child: left),
    );
    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxWidth < 900 || _mode == 2) return dragLeft;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 11, child: dragLeft),
            Expanded(flex: 9, child: pick == null ? const SizedBox() : BoardSide(key: ValueKey(pick['id']), game: pick, colors: colors, records: _records, preview: _previewId == pick['id'], onStop: () => setState(() => _previewId = null))),
          ],
        );
      },
    );
  }

  List<Widget> _tables(Set<String> leagues, DateTime today) {
    // every competition switched on, not only the day's, in the owner's order: his sports, then each one's
    // competitions as he put them (the owner, 2026-12-21: Serie A and the rest missing, the order alphabetical)
    final s = context.store;
    final hid = s.hiddenSports.toSet();
    final l = <String>[
      for (final sp in boardSportOrder(s))
        if (!hid.contains(sp) && (_sport == null || _sport == sp))
          ...s.leagueOrder(sp, [for (final x in leagueList) if (x.sport == sp && s.leagueChosen(x.name)) x.name]),
    ];
    if (l.isEmpty) return [Padding(padding: const EdgeInsets.all(30), child: Text('No games here.', style: ts(14, c: Ink0.dim)))];
    final pick = l.contains(_tableLeague) ? _tableLeague! : l.first;
    // the competitions in a list at the left, the picked one's table at the right (the owner, 2026-12-21: all of
    // them across the top, the table under them, looked bad)
    Widget row(String x) {
      final on = x == pick;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Card0(
          onTap: () => setState(() => _tableLeague = x),
          instant: true,
          radius: 10,
          color: on ? context.accent.withValues(alpha: 0.22) : Ink0.panel,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(children: [
              SizedBox(width: 24, height: 24, child: Center(child: leagueBadge(x, size: 22) ?? const Icon(Icons.emoji_events_rounded, size: 18, color: Ink0.dim))),
              const SizedBox(width: 10),
              Expanded(child: Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: on ? FontWeight.w700 : FontWeight.w500))),
            ]),
          ),
        ),
      );
    }

    return [
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 250, child: Column(children: [for (final x in l) row(x)])),
        const SizedBox(width: 18),
        Expanded(child: LeagueTablePart(key: ValueKey(pick), league: pick, teams: const {}, fallback: Text('No table for this competition.', style: ts(14, c: Ink0.dim)))),
      ]),
    ];
  }

  Widget _head(String t, int n, {bool dot = false}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
    child: Row(
      children: [
        if (dot) ...[const Icon(Icons.circle, size: 9, color: Ink0.live), const SizedBox(width: 8)],
        Expanded(child: Text(t, style: ts(13, w: FontWeight.w800).copyWith(letterSpacing: 0.8))),
        Text('$n ${n == 1 ? 'game' : 'games'}', style: ts(12.5, c: Ink0.dim)),
      ],
    ),
  );

  Widget _card(Row0 g, bool on, Map<String, String> colors, {bool narrow = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    // taken by its grip and put on another game, its competition moves there (the owner, 2026-12-22)
    child: BoardDrag(g: g, onDrop: (from) => setState(() => moveLeagueBefore(context.storeOnce, from, g)), child: GestureDetector(
      // a click picks it (its table and details at the right), a double click opens its page, holding it
      // down previews it (the owner, 2026-12-06)
      // another game picked ends the preview: it comes back only when held down again (the owner, 2026-12-06)
      // a click on the game already picked opens it (the owner, 2026-12-06), a double click too
      onTap: () {
        if (on) {
          setState(() => _previewId = null);
          openGame(context, '${g['id']}');
          return;
        }
        setState(() {
          if (_previewId != g['id']) _previewId = null;
          _picked = '${g['id']}';
        });
      },
      onDoubleTap: () {
        setState(() => _previewId = null);
        openGame(context, '${g['id']}');
      },
      onLongPress: () => setState(() => _picked = _previewId = '${g['id']}'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: context.store.pref(_cardPref) == 'rows'
            ? RowCard(g, on: on, colors: colors, records: _records)
            : BoardCard(g, on: on, narrow: narrow, colors: colors, records: _records),
      ),
    )),
  );

  static const _colsPref = 'sports.board_cols';

  /// The cards: in their teams' colours (as before), or 'rows', the phone's dark ones (the owner, 2026-12-08).
  static const _cardPref = 'sports.board_card';

  /// The game held down, previewing at the right.
  String? _previewId;
  final _list = ScrollController();
  List<Row0> _order = const [];

  /// The arrows go from game to game (Left / Right too when two a row), Enter opens the one picked, Space
  /// previews it.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_order.isEmpty) return KeyEventResult.ignored;
    final two = context.storeOnce.pref(_colsPref) == '2';
    final k = e.logicalKey;
    final at = _order.indexWhere((g) => g['id'] == _picked);
    final i = at < 0 ? 0 : at;
    int? to;
    if (k == LogicalKeyboardKey.arrowDown) to = i + (two ? 2 : 1);
    if (k == LogicalKeyboardKey.arrowUp) to = i - (two ? 2 : 1);
    if (two && k == LogicalKeyboardKey.arrowRight) to = i + 1;
    if (two && k == LogicalKeyboardKey.arrowLeft) to = i - 1;
    if (k == LogicalKeyboardKey.space && at >= 0) {
      setState(() => _previewId = '${_order[at]['id']}');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter && at >= 0) {
      openGame(context, '${_order[at]['id']}');
      return KeyEventResult.handled;
    }
    if (to == null) return KeyEventResult.ignored;
    to = to.clamp(0, _order.length - 1);
    setState(() {
      _previewId = null;
      _picked = '${_order[to!]['id']}';
    });
    // kept in sight, roughly by its place in the list
    if (_list.hasClients) {
      final rows = two ? to ~/ 2 : to;
      final y = (rows * 168.0 + 260).clamp(0.0, _list.position.maxScrollExtent);
      if (y < _list.offset + 120 || y > _list.offset + _list.position.viewportDimension - 200) {
        _list.animateTo((y - 200).clamp(0.0, _list.position.maxScrollExtent), duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    }
    return KeyEventResult.handled;
  }

  /// Each competition's teams' colours, and their records from its table, read once.
  final _colors = <String, Map<String, String>>{};
  final _records = <String, String>{};
  final _asked = <String>{};

  void _want(Set<String> leagues) {
    for (final l in leagues) {
      if (!_asked.add(l)) continue;
      teamColors(l).then((m) {
        if (mounted && m.isNotEmpty) setState(() => _colors[l] = m);
      });
      // the standings only, not the season's games: one ask per competition at most (ESPN refused too many)
      leagueStandings(l, context.storeOnce.supportDir).then((groups) {
        if (!mounted || groups == null) return;
        setState(() {
          for (final gr in groups) {
            for (final t in gr.lines) {
              _records[t.team] = '${t.won}-${t.drawn}-${t.lost}';
            }
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  /// A sport's own menu: moved along the row, first, or hidden.
  Future<void> _sportMenu(BuildContext c, String sp, Offset at) async {
    final s = context.storeOnce;
    final order = boardSportOrder(s);
    final i = order.indexOf(sp);
    final got = await showMenu<int>(
      context: c,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: Ink0.solid,
      items: [
        if (i > 0) const PopupMenuItem(value: -1, child: Text('Move left')),
        if (i < order.length - 1) const PopupMenuItem(value: 1, child: Text('Move right')),
        if (i > 0) const PopupMenuItem(value: -99, child: Text('Move to the start')),
        const PopupMenuItem(value: 0, child: Text('Hide this sport')),
      ],
    );
    if (got == null) return;
    if (got == 0) return s.setSportHidden(sp, true);
    order.insert(got == -99 ? 0 : i + got, order.removeAt(i));
    s.setSportTabOrder(order);
  }
}

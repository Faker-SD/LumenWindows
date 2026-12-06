import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/league_table.dart';
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart';
import '../core/data/team_colors.dart';
import '../core/data/sports_layout_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import '../core/device.dart' show isTv;
import 'sports.dart' show SportsScreen;
import 'game_card.dart';
import 'match_table.dart';
import 'sports_board_side.dart';
import 'sports_board_edit.dart';
import 'sports_days.dart';
import 'sports_fold.dart' show leagueBadge;
import 'sports_refresh.dart';

/// Which Sports a person sees: the classic page, or the board as on Lumen's TV and phone.
const sportsLookPref = 'sports.look';

/// The Sports tab: the board when chosen (not on a TV), else the classic page, one press apart.
class SportsTab extends StatelessWidget {
  const SportsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (!isTv && s.pref(sportsLookPref) == 'board') return SportsBoard(onClassic: () => s.setPref(sportsLookPref, 'classic'));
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
  DateTime? _day;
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
      color: on && !plain ? Ink0.text : Colors.transparent,
      edge: on && plain ? _orange : Ink0.line,
      pad: EdgeInsets.symmetric(horizontal: plain ? 12 : 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: on && !plain ? Ink0.bg : Ink0.dim), const SizedBox(width: 6)],
          Text(label, style: ts(13.5, w: on ? FontWeight.w800 : FontWeight.w600, c: on && !plain ? Ink0.bg : (on ? _orange : Ink0.text))),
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

    bool keep(Row0 g) => (_sport == null || g['sport'] == _sport) && (_mode != 0 || gameKeys(g).any(p.followed.contains));
    final live = b.live.where(keep).toList()..sort(byOrder);
    final later = [...b.later, ...b.soon].where(keep).toList()..sort(byOrder);
    final over = b.finished.where(keep).toList()..sort(byOrder);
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

    final left = ListView(
      padding: const EdgeInsets.fromLTRB(28, 4, 12, 40),
      children: [
        Row(
          children: [
            Text('Sports', style: titleStyle),
            const Spacer(),
            const RefreshScoresKey(),
            const SizedBox(width: 6),
            Tooltip(
              message: 'The classic look',
              child: Card0(onTap: widget.onClassic, radius: 20, pad: const EdgeInsets.all(9), child: const Icon(Icons.swap_horiz_rounded, size: 20)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          runSpacing: 8,
          children: [
            _chip('My Sports', _mode == 0, () => setState(() => _mode = 0), icon: Icons.star_outline_rounded),
            _chip('All Events', _mode == 1, () => setState(() => _mode = 1), icon: Icons.calendar_today_rounded, count: b.live.length),
            _chip('Tables', _mode == 2, () => setState(() => _mode = 2), icon: Icons.emoji_events_outlined),
          ],
        ),
        const SizedBox(height: 10),
        DayBar(value: _day, onPick: _pickDay),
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
        Card0(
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
        if (_dayLoading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_mode == 2)
          ..._tables(leagues, today)
        else ...[
          if (live.isNotEmpty) _head('LIVE NOW', live.length, dot: true),
          for (final g in live) _card(g, g == pick, colors),
          if (later.isNotEmpty) _head(_day == null || _day == today ? 'LATER' : 'GAMES', later.length),
          for (final g in later) _card(g, g == pick, colors),
          if (over.isNotEmpty) _head('FINISHED', over.length),
          for (final g in over) _card(g, g == pick, colors),
          if (shown.isEmpty && !_dayLoading)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Text(_mode == 0 ? 'None of your teams plays this day. Follow a team from one of its games.' : 'No games here.', style: ts(14, c: Ink0.dim)),
            ),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxWidth < 900 || _mode == 2) return left;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 11, child: left),
            Expanded(flex: 9, child: pick == null ? const SizedBox() : BoardSide(key: ValueKey(pick['id']), game: pick, colors: colors, records: _records)),
          ],
        );
      },
    );
  }

  List<Widget> _tables(Set<String> leagues, DateTime today) {
    final l = leagues.toList()..sort();
    if (l.isEmpty) return [Padding(padding: const EdgeInsets.all(30), child: Text('No games here.', style: ts(14, c: Ink0.dim)))];
    final pick = l.contains(_tableLeague) ? _tableLeague! : l.first;
    return [
      const SizedBox(height: 14),
      Wrap(runSpacing: 8, children: [for (final x in l) _chip(x, x == pick, () => setState(() => _tableLeague = x), plain: true)]),
      const SizedBox(height: 14),
      LeagueTablePart(key: ValueKey(pick), league: pick, teams: const {}, fallback: Text('No table for this competition.', style: ts(14, c: Ink0.dim))),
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

  Widget _card(Row0 g, bool on, Map<String, String> colors) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: GestureDetector(
      onTap: () => setState(() => _picked = '${g['id']}'),
      onDoubleTap: () => openGame(context, '${g['id']}'),
      child: MouseRegion(cursor: SystemMouseCursors.click, child: BoardCard(g, on: on, colors: colors, records: _records)),
    ),
  );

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
      _subs.add(leagueTable(l, context.storeOnce.supportDir).listen((groups) {
        if (!mounted || groups == null) return;
        setState(() {
          for (final gr in groups) {
            for (final t in gr.lines) {
              _records[t.team] = '${t.won}-${t.drawn}-${t.lost}';
            }
          }
        });
      }, onError: (_) {}));
    }
  }

  final _subs = <StreamSubscription<List<TableGroup>?>>[];

  @override
  void dispose() {
    for (final x in _subs) {
      x.cancel();
    }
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

/// A game as the TV's board shows it: each side in its colour fading across, the crest, the score; on the right
/// the competition's badge and name, LIVE beside the minute and a bar. A race or a golf week: one line.
class BoardCard extends StatelessWidget {
  const BoardCard(this.g, {super.key, this.on = false, this.big = false, this.colors = const {}, this.records = const {}});
  final Row0 g;
  final bool on;
  final bool big;

  /// Teams' colours and records by name, when the feed's own rows have none.
  final Map<String, String> colors;
  final Map<String, String> records;

  static const navy = Color(0xFF161A2E);

  static LinearGradient fade(Color c) => LinearGradient(colors: [Color.lerp(c, navy, 0.08)!, Color.lerp(c, navy, 0.5)!, Color.lerp(c, navy, 0.88)!]);

  static double pct(Row0 g) {
    final c = '${g['clock'] ?? ''}';
    final m = RegExp(r"^(\d+)'").firstMatch(c);
    if (m != null) return (int.parse(m.group(1)!) / 90).clamp(0.04, 1.0);
    if (c.toUpperCase().contains('HT')) return 0.5;
    final q = RegExp(r'(\d)(st|nd|rd|th)').firstMatch(c);
    return q != null ? (int.parse(q.group(1)!) / 4).clamp(0.1, 1.0) : 0.5;
  }

  static String when(Row0 g) {
    if (g['state'] == 'post') return '${g['clock'] ?? 'Final'}';
    final at = (g['start_at'] as int?) ?? 0;
    if (at == 0) return '${g['clock'] ?? ''}';
    final t = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${'${t.minute}'.padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  Widget _side(String side, String score) {
    final name = '${g[side] ?? ''}';
    final rec = records[name];
    // bigger, about eight to a screen (the owner, 2026-12-05: twelve were too small)
    return Container(
      height: big ? 84 : 76,
      padding: const EdgeInsets.only(left: 14, right: 18),
      decoration: BoxDecoration(gradient: fade(teamColor((g['${side}_color'] as String?) ?? colors[name], name))),
      child: Row(
        children: [
          TeamCrest(g['${side}_logo'] as String?, name, short: g['${side}_short'] as String?, size: big ? 54 : 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(big ? 22 : 20, w: FontWeight.w800)),
                if (rec != null) Text(rec, style: ts(13, w: FontWeight.w600, c: const Color(0xCCFFFFFF))),
              ],
            ),
          ),
          Text(score, style: ts(big ? 36 : 32, w: FontWeight.w900)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = g['state'] == 'in';
    final league = '${g['league'] ?? ''}';
    final field = g['kind'] != 'team';
    final scores = g['state'] != 'pre' && g['home_score'] != null;
    final right = SizedBox(
      width: 176,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ?leagueBadge(league, size: 34),
                const SizedBox(width: 8),
                Expanded(child: Text(league, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12, w: FontWeight.w700, c: Ink0.dim))),
              ],
            ),
            const SizedBox(height: 12),
            if (live) ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Ink0.live, borderRadius: BorderRadius.circular(8)),
                    child: Text('● LIVE', style: ts(11, w: FontWeight.w800)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${g['clock'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800))),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: pct(g), minHeight: 4, backgroundColor: Ink0.line, valueColor: const AlwaysStoppedAnimation(Color(0xFFFF5A6E))),
              ),
            ] else
              Text(when(g), maxLines: 2, style: ts(16, w: FontWeight.w800)),
          ],
        ),
      ),
    );
    final body = field
        ? Container(
            height: big ? 110 : 96,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(gradient: fade(const Color(0xFF3A3F6A))),
            child: Row(
              children: [
                ?leagueBadge(league, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(league, style: ts(13, w: FontWeight.w700, c: Ink0.dim)),
                      Text('${g['event'] ?? league}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(big ? 22 : 20, w: FontWeight.w800)),
                    ],
                  ),
                ),
              ],
            ),
          )
        : Column(children: [_side('home', scores ? '${g['home_score']}' : ''), _side('away', scores ? '${g['away_score']}' : '')]);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? _orange : const Color(0x59FFFFFF), width: on ? 2.5 : 1),
        ),
        color: navy,
        child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: body), right])),
      ),
    );
  }
}

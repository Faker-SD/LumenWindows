import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/match_data.dart';
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart' show warmLeagueTable;
import '../core/db.dart';
import '../core/device.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'game_card.dart' show openGame;
import 'match_box.dart';
import 'match_game_stats.dart';
import 'match_goals.dart' show soccerGame;
import 'match_lists.dart';
import 'match_sections.dart';
import 'match_pitch.dart';
import 'match_stats.dart';
import 'match_table.dart';

const _liveEvery = Duration(seconds: 45);

/// The detail under a game's board. Only what the sport has appears, one tab at
/// a time, and it asks the feed only while this page is on screen.
class MatchCentre extends StatefulWidget {
  const MatchCentre(this.g, {super.key, required this.hide, required this.hideOthers, this.momentumAside = false, this.inLeaders});
  final Row0 g;

  /// The page draws the momentum beside its preview (game_facts.dart).
  final bool momentumAside;

  /// In the leaders' place in Stats, when the page shows them beside its preview.
  final Widget? inLeaders;

  /// Hide this game's result. False once the user reveals it.
  final bool hide;

  /// The Hide scores setting itself, which covers every other result.
  final bool hideOthers;

  @override
  State<MatchCentre> createState() => _MatchCentreState();
}

class _MatchCentreState extends State<MatchCentre> {
  Timer? _timer;
  MatchData? _data;
  String? _tab;
  bool _begun = false;
  bool _seen = true;

  // Until the first answer, the box says it is loading rather than look empty.
  bool _asked = false;

  // The last ask got no answer (the feed stalled or failed), so the box says so rather than "no stats".
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_liveEvery, (_) => _tick());
    // A soccer table is fetched as the page opens, so its tab is ready when pressed.
    final g = widget.g;
    if (soccerGame(g)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) warmLeagueTable('${g['league']}', context.storeOnce.supportDir);
      });
    }
  }

  // The player covers this page without closing it, and the ticker mode tells.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final seen = TickerMode.valuesOf(context).enabled;
    final back = seen && !_seen;
    _seen = seen;
    if (!_begun) {
      _begun = true;
      _data = context.storeOnce.matchKnown(widget.g);
      _load();
    } else if (back) {
      _tick();
    }
  }

  @override
  void didUpdateWidget(MatchCentre old) {
    super.didUpdateWidget(old);
    if (old.g['state'] != widget.g['state']) _load();
  }

  // Live data is good for less than this, so a live game asks on every tick.
  // Others wait out their longer keep, which still catches lineups before kickoff.
  void _tick() {
    if (_seen) _load();
  }

  // A failed fetch comes back null and leaves the page as it was.
  Future<void> _load() async {
    final got = await context.storeOnce.matchFor(widget.g);
    if (!mounted) return;
    setState(() {
      _asked = true;
      _failed = got == null;
      if (got != null) _data = got;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Map<String, String> _tabs(MatchData v, List<CardRow> card) {
    final g = widget.g;
    final fights = g['sport'] == 'Fighting';
    final facts = fights ? v.records.isNotEmpty : _ranked(v, g);
    final soccer = soccerGame(g);
    final summary = soccer && g['state'] != 'pre' && (v.moments.isNotEmpty || v.stats.isNotEmpty || v.beats.isNotEmpty);
    // Other sports put the score by period and the leaders with the team stats.
    final stats = v.stats.isNotEmpty || v.beats.isNotEmpty || (!soccer && (v.line != null || v.leaders.isNotEmpty));
    final parts = <String, String>{
      if (v.board != null) 'board': v.board!.earlier ? 'Results' : 'Leaderboard',
      if (card.length > 1 || facts) 'card': fights ? 'Fight card' : 'This round',
      // A soccer game under way or over has its timeline and stats together.
      if (summary) 'summary': 'Summary',
      if (!summary && (v.moments.isNotEmpty || v.winHome.isNotEmpty)) 'moments': 'Timeline',
      if (!summary && stats) 'stats': 'Stats',
      if (v.box.isNotEmpty) 'box': 'Box score',
      if (v.lineups.isNotEmpty) 'lineups': 'Lineups',
      if (v.standings.isNotEmpty) 'table': 'Table',
      if (v.form.any((t) => t.games.isNotEmpty) || v.meetings.isNotEmpty) 'form': 'Form',
    };
    // Before a game, what led up to it is what there is to read. During it the
    // score by period comes first, and after it the stats and box score.
    final lead = switch (g['state']) {
      'pre' => const ['form'],
      'post' => const ['summary', 'stats', 'box', 'lineups'],
      _ => const ['summary', 'stats'],
    };
    return {
      for (final k in lead)
        if (parts.containsKey(k)) k: parts[k]!,
      for (final e in parts.entries)
        if (!lead.contains(e.key)) e.key: e.value,
    };
  }

  // A team in the table opens its own game of this round, if Vesper has it.
  void _openTeam(String team) {
    final g = widget.g;
    final found = context.storeOnce.gameNear('${g['league']}', team, (g['start_at'] as int?) ?? nowS());
    if (found == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('No $team game near this one is on the schedule.'), width: 460));
      return;
    }
    if (found['id'] != g['id']) openGame(context, found['id'] as String);
  }

  bool _ranked(MatchData v, Row0 g) => v.ranks.containsKey(g['away']) || v.ranks.containsKey(g['home']);

  Widget _part(String tab, MatchData v, List<CardRow> card) {
    final g = widget.g;
    return switch (tab) {
      'board' => BoardPart(v.board!),
      'card' => CardPart(card, v, g),
      'moments' => TimelinePart(v, g),
      'stats' when soccerGame(g) => StatsTab(v, g),
      'stats' => GameStatsTab(v, g, inLeaders: widget.inLeaders),
      'box' => BoxScorePart(v, g),
      'summary' => SummaryTab(v, g, momentumAside: widget.momentumAside),
      // With both sides on the pitch, the substitutes go under it on each side's half; otherwise the lists as before.
      'lineups' when canPitch(v.lineups) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PitchView(v.lineups, homeLeft: homeFirst(g), logos: {'home': g['home_logo'] as String?, 'away': g['away_logo'] as String?}),
          BenchPart(v.lineups, homeLeft: homeFirst(g)),
        ],
      ),
      'lineups' => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [PitchView(v.lineups, homeLeft: homeFirst(g)), LineupsPart(v.lineups)]),
      // Soccer gets the full table with form and next games; it shows the game's own table until that comes.
      'table' when soccerGame(g) => LeagueTablePart(
        league: '${g['league']}',
        teams: {'${g['home']}', '${g['away']}'},
        fallback: StandingsPart(v.standings, onTeam: _openTeam),
        onTeam: _openTeam,
      ),
      'table' => StandingsPart(v.standings, onTeam: _openTeam),
      _ => FormPart(v),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final g = widget.g;
    final view = (_data ?? MatchData(id: '${g['id']}')).shown(hide: widget.hide, hideOthers: widget.hideOthers, rowState: g['state'] as String?);
    final card = cardRows(s.matesOf(g), here: '${g['id']}', hide: widget.hideOthers, fights: g['sport'] == 'Fighting');
    final tabs = _tabs(view, card);
    final tab = tabs.containsKey(_tab) ? _tab! : tabs.keys.firstOrNull;
    // The box shows on every game page, so an empty one says why.
    final waiting = tab == null && !view.hidden;
    // Why the box is empty, in plain words (the owner, 2026-12-06: a game at 85' said "no stats yet").
    final delay = s.scoreDelayS;
    final note = !_asked
        ? 'Loading stats and lineups…'
        : delay > 0 && g['state'] == 'in' && _data == null
        ? 'Stats and lineups come ${delay >= 60 ? '${delay ~/ 60} min' : '$delay s'} behind, like the score (Settings → Delay scores).'
        : _failed
        ? "ESPN didn't send this game's stats this time. Lumen asks again every ${g['state'] == 'in' ? 'half minute' : 'few minutes'}."
        : 'No stats or lineups for this game yet.';
    return AnimatedSize(
      duration: motion(context, glide),
      curve: ease,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tab != null) MatchTabs(tabs, tab, onPick: (t) => setState(() => _tab = t)),
            if (waiting)
              Card0(pad: const EdgeInsets.symmetric(horizontal: 20, vertical: 18), child: Text(note, style: ts(14, c: Ink0.dim))),
            if (tab != null) ...[
              const SizedBox(height: 12),
              KeyedSubtree(key: ValueKey(tab), child: _part(tab, view, card)),
            ],
            if (view.hidden) ...[
              const SizedBox(height: 14),
              Text('What would give the result away stays hidden with your scores.', style: ts(13.5, c: Ink0.faint)),
            ],
          ],
        ),
      ),
    );
  }
}

/// The match centre's tabs in a bar of their own, the open one underlined.
/// A TV moves through them by focus, so it keeps the usual picker.
class MatchTabs extends StatelessWidget {
  const MatchTabs(this.tabs, this.value, {super.key, required this.onPick});
  final Map<String, String> tabs;
  final String value;
  final ValueChanged<String> onPick;

  Widget _tab(BuildContext context, String key, String label) {
    final on = key == value;
    return InkWell(
      onTap: () => onPick(key),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: ts(15, w: on ? FontWeight.w600 : FontWeight.w500, c: on ? Ink0.text : Ink0.dim)),
            const SizedBox(height: 11),
            AnimatedContainer(
              duration: motion(context, quick),
              height: 3,
              width: on ? 36 : 0,
              decoration: ShapeDecoration(color: context.accent, shape: const StadiumBorder()),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isTv) return Strip0(wheel: false, child: Picker0<String>(items: tabs, value: value, onPick: onPick));
    return Container(
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(16)),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Strip0(
        wheel: false,
        child: Row(mainAxisSize: MainAxisSize.min, children: [for (final e in tabs.entries) _tab(context, e.key, e.value)]),
      ),
    );
  }
}

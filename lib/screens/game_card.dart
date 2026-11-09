import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/finder.dart';
import '../core/brain/scores.dart';
import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/device.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'sports_fold.dart' show leagueBadge;

// A game's card and the small pieces every sports screen shares, kept apart
// from sports.dart so that page stays near the size convention.

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Today 7:30 PM", "Tomorrow 7:30 PM" or "Sat 7:30 PM".
String gameWhen(int s) {
  final t = DateTime.fromMillisecondsSinceEpoch(s * 1000);
  final n = DateTime.now();
  final days = (DateTime(t.year, t.month, t.day).difference(DateTime(n.year, n.month, n.day)).inHours / 24).round();
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => _days[t.weekday - 1],
  };
  return '$day ${clock(s)}';
}

void openGame(BuildContext context, String id) => context.push('/game/${Uri.encodeComponent(id)}');

/// How sure the brain is about a feed, always shown next to its reason.
class CertaintyChip extends StatelessWidget {
  const CertaintyChip(this.f, {super.key});
  final Feed f;
  @override
  Widget build(BuildContext context) {
    final c = f.score >= Score.sure ? Ink0.good : (f.score >= Score.likely ? context.accent : Ink0.dim);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: ShapeDecoration(color: c.withValues(alpha: 0.16), shape: squircle(6)),
      child: Text(f.certainty, style: ts(12, w: FontWeight.w500, c: c)),
    );
  }
}

/// The icon for a sport, in one consistent weight.
IconData sportIcon(String sport) => switch (sport) {
  'Football' => Icons.sports_football_rounded,
  'Basketball' => Icons.sports_basketball_rounded,
  'Baseball' => Icons.sports_baseball_rounded,
  'Hockey' => Icons.sports_hockey_rounded,
  'Field hockey' => Icons.sports_hockey_rounded,
  'Soccer' => Icons.sports_soccer_rounded,
  'Tennis' => Icons.sports_tennis_rounded,
  'Golf' => Icons.sports_golf_rounded,
  'Racing' => Icons.sports_motorsports_rounded,
  'Motorcycling' => Icons.two_wheeler_rounded,
  'Fighting' => Icons.sports_mma_rounded,
  'Boxing' => Icons.sports_mma_rounded,
  'Rugby' => Icons.sports_rugby_rounded,
  'Cricket' => Icons.sports_cricket_rounded,
  'Volleyball' => Icons.sports_volleyball_rounded,
  'Cycling' => Icons.directions_bike_rounded,
  'Swimming' => Icons.pool_rounded,
  'Skiing' => Icons.downhill_skiing_rounded,
  'Athletics' => Icons.directions_run_rounded,
  'Darts' => Icons.track_changes_rounded,
  'Snooker' => Icons.circle_outlined,
  'Wrestling' => Icons.sports_kabaddi_rounded,
  'Horse racing' => Icons.emoji_events_outlined,
  _ => Icons.emoji_events_outlined,
};

/// One competitor's line on a card: flag or crest, name, then score or sets.
class _SideRow extends StatelessWidget {
  const _SideRow({required this.name, required this.short, required this.logo, required this.score, required this.sets, required this.dim, required this.won, this.crest = true});
  final String? name;
  final String? short;
  final String? logo;
  final String? score;
  final List<String> sets;
  final bool dim;
  final bool won;

  /// A PC's card shows the crests in its picture band, so its rows leave them out.
  final bool crest;
  @override
  Widget build(BuildContext context) {
    final color = dim ? Ink0.faint : Ink0.text;
    return Row(
      children: [
        if (crest) ...[TeamCrest(logo, name ?? 'TBD', short: short, size: 26), const SizedBox(width: 10)],
        Expanded(child: Text(name ?? 'TBD', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: won || !crest ? FontWeight.w600 : FontWeight.w400, c: color))),
        for (final s in sets) SizedBox(width: 28, child: Text(s, textAlign: TextAlign.right, style: ts(15, w: won ? FontWeight.w600 : FontWeight.w400, c: color))),
        if (score != null) Text(score!, style: ts(crest ? 19 : 17, w: crest ? FontWeight.w600 : FontWeight.w700, c: color)),
      ],
    );
  }
}

class GameCard extends StatelessWidget {
  const GameCard(this.g, {super.key, this.picked = false, this.onPick, this.followed, this.hide});
  final Row0 g;
  final bool picked;

  /// When set the card picks the game for Multi instead of opening its page.
  final VoidCallback? onPick;

  /// Followed teams and Hide scores, when a page full of cards has read them
  /// once already. Otherwise each card reads them itself.
  final Set<String>? followed;
  final bool? hide;

  // A TV shows more rows of them, with the channel beside the league.
  // A PC's card carries a picture band over the scores; a TV keeps them plain.
  // The picture band and the scores under it share the card evenly (the owner's call, 2026-11-07).
  static const _band = 100.0;
  static double get height => isTv ? 112.0 : _band * 2;

  String _status(bool hide) => switch (g['state']) {
    'in' => '${g['clock'] ?? 'Live'}',
    'post' => hide ? 'Finished' : '${g['clock'] ?? 'Final'}',
    _ => timeUnset(g) ? 'Time to be set' : gameWhen(g['start_at'] as int).replaceFirst('Today ', ''),
  };

  // The tournament is what people recognize, so it leads over the tour's name.
  String get _head => switch (g['kind']) {
    'team' || null => '${g['league']}',
    _ => '${g['event'] ?? g['league']}',
  };

  String? get _foot => switch (g['kind']) {
    'duel' => [g['round'], if (isDoubles(g)) 'Doubles'].whereType<String>().join(', '),
    _ => '${g['networks'] ?? ''}',
  };

  Widget _field(bool hide) {
    final leader = g['leader'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${g['round'] ?? g['league']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(19, w: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(leader == null || hide ? '${g['league']}' : leader, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim)),
      ],
    );
  }

  // The picture band: the two sides on their colours with their crests or
  // flags, in the order the rows below use, or an event's wash.
  Widget _picture(String? sport) {
    if (g['kind'] == 'field' || g['home'] == null || g['away'] == null) {
      // The header names the event, so the band names the competition.
      return EventWash(name: '${g['league'] ?? g['event']}', icon: sportIcon(sport ?? ''), height: _band);
    }
    final (first, second) = sidesInOrder(g);
    Color color(String side) => teamColor(g['${side}_color'] as String?, '${g[side]}');
    Widget crest(String side) => TeamCrest(g['${side}_logo'] as String?, '${g[side]}', short: g['${side}_short'] as String?, size: 60);
    return TeamSplit(left: color(first), right: color(second), leftCrest: crest(first), rightCrest: crest(second), height: _band);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final hide = this.hide ?? s.hideScores;
    final live = g['state'] == 'in';
    final show = g['state'] != 'pre' && !hide;
    final a = int.tryParse('${g['away_score']}');
    final h = int.tryParse('${g['home_score']}');
    final over = show && g['state'] == 'post' && a != null && h != null;
    final won = show ? g['winner'] as String? : null;
    final mine = gameKeys(g).any((followed ?? s.followed).contains);
    final foot = _foot ?? '';
    // A competition's flag or logo where it has one, else its sport's icon.
    final sport = g['sport'] as String? ?? leagueList.where((l) => l.name == g['league']).firstOrNull?.sport;
    final badge = (_head == g['league'] ? leagueBadge(_head, size: 14) : null) ?? (sport == null ? null : Icon(sportIcon(sport), size: 14, color: Ink0.dim));
    List<String> sets(String side) => !show || g[side] == null ? const [] : '${g[side]}'.split(',');
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (onPick != null) ...[
                Icon(picked ? Icons.check_circle_rounded : Icons.circle_outlined, size: 17, color: picked ? context.accent : Ink0.faint),
                const SizedBox(width: 8),
              ],
              // The league's flag, or a European cup's own logo, before its name.
              if (badge != null) ...[badge, const SizedBox(width: 6)],
              Expanded(child: Text(isTv && foot.isNotEmpty ? '$_head  $foot' : _head, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w500, c: Ink0.dim))),
              if (mine) ...[const SizedBox(width: 6), const Icon(Icons.star_rounded, size: 14, color: Ink0.dim)],
              const SizedBox(width: 10),
              if (live) ...[const LiveDot(size: 6), const SizedBox(width: 6)],
              Text(_status(hide), maxLines: 1, style: ts(12.5, w: live ? FontWeight.w500 : FontWeight.w400, c: live ? Ink0.live : Ink0.dim)),
            ],
          ),
          const Spacer(),
          if (g['kind'] == 'field')
            _field(hide)
          else ...[
            // Soccer and the like put the home side on top.
            for (final (i, side) in [sidesInOrder(g).$1, sidesInOrder(g).$2].indexed) ...[
              if (i > 0) const SizedBox(height: 7),
              _SideRow(
                name: g[side] as String?,
                short: g['${side}_short'] as String?,
                logo: g['${side}_logo'] as String?,
                score: show ? g['${side}_score'] as String? : null,
                sets: sets('${side}_lines'),
                dim: side == 'away' ? (over && a < h) || won == 'home' : (over && h < a) || won == 'away',
                won: won == side,
              ),
            ],
          ],
          const Spacer(),
          if (!isTv) Text(foot, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
        ],
    );
    if (isTv) {
      return Card0(onTap: onPick ?? () => openGame(context, g['id'] as String), pad: const EdgeInsets.fromLTRB(14, 9, 14, 8), color: picked ? Ink0.raised : Ink0.panel, child: body);
    }
    // A PC's card: the picture band with the status on it, the two sides
    // with their scores, and the competition and its channels along the foot.
    final rows = g['kind'] == 'field'
        ? _field(hide)
        : Column(
            children: [
              for (final (i, side) in [sidesInOrder(g).$1, sidesInOrder(g).$2].indexed) ...[
                if (i > 0) const SizedBox(height: 6),
                _SideRow(
                  name: g[side] as String?,
                  short: g['${side}_short'] as String?,
                  logo: g['${side}_logo'] as String?,
                  score: show ? g['${side}_score'] as String? : null,
                  sets: sets('${side}_lines'),
                  dim: side == 'away' ? (over && a < h) || won == 'home' : (over && h < a) || won == 'away',
                  won: won == side,
                  crest: false,
                ),
              ],
            ],
          );
    return Card0(
      onTap: onPick ?? () => openGame(context, g['id'] as String),
      pad: EdgeInsets.zero,
      color: picked ? Ink0.raised : Ink0.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: Stack(
              children: [
                _picture(sport),
                Positioned(left: 10, top: 10, child: _StatusPill(_status(hide), live: live)),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Row(
                    children: [
                      if (mine) const _Mark(Icons.star_rounded),
                      if (onPick != null) ...[const SizedBox(width: 6), _Mark(picked ? Icons.check_circle_rounded : Icons.circle_outlined, on: picked)],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  rows,
                  const Spacer(),
                  Row(
                    children: [
                      if (badge != null) ...[badge, const SizedBox(width: 6)],
                      Flexible(child: Text(_head, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w500, c: Ink0.dim))),
                      if (foot.isNotEmpty) ...[const SizedBox(width: 8), Expanded(child: Text(foot, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)))],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The game's state on its picture band: live in red with its clock, else
/// the start time or the result on a dark pill.
class _StatusPill extends StatelessWidget {
  const _StatusPill(this.text, {required this.live});
  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: live ? Ink0.live : const Color(0xA6000000), borderRadius: BorderRadius.circular(6)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (live) ...[Container(width: 5, height: 5, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)), const SizedBox(width: 5)],
        Text(text, maxLines: 1, style: ts(11.5, w: FontWeight.w700, c: Colors.white)),
      ],
    ),
  );
}

/// A small mark on the band's corner: a followed team, or picked for Multi.
class _Mark extends StatelessWidget {
  const _Mark(this.icon, {this.on = false});
  final IconData icon;
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: const BoxDecoration(color: Color(0xA6000000), shape: BoxShape.circle),
    child: Icon(icon, size: 15, color: on ? context.accent : Colors.white),
  );
}

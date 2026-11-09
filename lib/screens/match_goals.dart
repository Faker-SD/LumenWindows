import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/brain/teams.dart' show leagueList;
import '../core/data/match_data.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';

/// Whether [g] is a soccer game, by its sport or else by its competition.
bool soccerGame(Row0 g) => g['sport'] == 'Soccer' || leagueList.any((l) => l.name == g['league'] && l.sport == 'Soccer');

/// Who scored, and when, under a soccer game's score: each side's scorers
/// under its own name, a player's goals on one line. Only shown with the
/// score, so hidden scores stay hidden.
class GoalsLine extends StatefulWidget {
  const GoalsLine(this.g, {super.key});
  final Row0 g;
  @override
  State<GoalsLine> createState() => _GoalsLineState();
}

class _GoalsLineState extends State<GoalsLine> {
  late Future<MatchData?> _data = context.storeOnce.matchFor(widget.g);

  // A new goal on the board asks again; the detail is kept, so this is cheap.
  String _score(Row0 g) => '${g['home_score']}-${g['away_score']}';

  @override
  void didUpdateWidget(GoalsLine old) {
    super.didUpdateWidget(old);
    if (_score(old.g) != _score(widget.g) || old.g['id'] != widget.g['id']) _data = context.storeOnce.matchFor(widget.g);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MatchData?>(
    future: _data,
    builder: (_, got) {
      final goals = [for (final m in got.data?.moments ?? const <Moment>[]) if (m.kind == 'score' && m.when != 'Pens') m];
      if (goals.isEmpty) return const SizedBox.shrink();
      final (left, right) = sidesInOrder(widget.g);
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _side(goals, left, CrossAxisAlignment.end, TextAlign.right)),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 14), child: Icon(Icons.sports_soccer_rounded, size: 15, color: Ink0.dim)),
            Expanded(child: _side(goals, right, CrossAxisAlignment.start, TextAlign.left)),
          ],
        ),
      );
    },
  );

  Widget _side(List<Moment> goals, String side, CrossAxisAlignment align, TextAlign text) {
    // A player's goals together, in the order the first one came.
    final by = <String, List<String>>{};
    for (final m in goals.where((m) => m.side == side)) {
      final t = m.title.toLowerCase();
      final mark = t.contains('own goal') ? ' (OG)' : (t.contains('penalty') ? ' (P)' : '');
      by.putIfAbsent(m.who ?? 'Goal', () => []).add('${m.when}$mark');
    }
    return Column(
      crossAxisAlignment: align,
      children: [
        for (final MapEntry(:key, :value) in by.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('$key ${value.join(', ')}', textAlign: text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
          ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/match_data.dart';
import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/look.dart';
import 'match_game_stats.dart' show LeadersPart;
import 'match_momentum.dart';
import 'sports_board_card.dart' show BoardCard;

/// The score beside the preview, with who scored inside it, and under it the run of play (the owner, 2026-12-06),
/// drawn as the match centre draws it. The match data is the match centre's own, read where it's kept, so
/// this costs no request. Nothing while scores are hidden.
class GameFacts extends StatefulWidget {
  const GameFacts(this.g, {super.key, this.hide = false});
  final Row0 g;
  final bool hide;

  @override
  State<GameFacts> createState() => _GameFactsState();
}

class _GameFactsState extends State<GameFacts> {
  MatchData? _data;
  Timer? _every;

  // The match centre asks the feed; this only reads what it keeps, every few seconds, so it asks nothing.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_every != null) return;
    _data = context.storeOnce.matchKnown(widget.g);
    _every = Timer.periodic(const Duration(seconds: 3), (_) {
      final got = context.storeOnce.matchKnown(widget.g);
      if (got != null && !identical(got, _data)) setState(() => _data = got);
    });
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  /// Each side's scorers, surname and minute, in the order they scored.
  Map<String, String> _scorers(MatchData? v) {
    if (v == null || widget.hide) return const {};
    // one name with all its minutes: "Palmer 50', 75'"
    final out = <String, Map<String, List<String>>>{};
    for (final m in v.moments.where((m) => m.kind == 'score' && m.side != null)) {
      final who = (m.who ?? '').trim().split(' ').last;
      if (who.isEmpty) continue;
      out.putIfAbsent(m.side!, () => {}).putIfAbsent(who, () => []).add(m.when);
    }
    return {for (final e in out.entries) e.key: [for (final p in e.value.entries) '${p.key} ${p.value.join(', ')}'].join(' · ')};
  }

  @override
  Widget build(BuildContext context) {
    final v = _data;
    final card = BoardCard(widget.g, big: true, scorers: _scorers(v));
    // a game with no run of play (NBA, NFL): its leaders under the score, with the two crests (the owner, 2026-12-06)
    if (!widget.hide && v != null && v.beats.isEmpty && v.leaders.isNotEmpty) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [card, const SizedBox(height: 12), LeadersPart(v, widget.g)]);
    }
    if (widget.hide || v == null || v.beats.isEmpty) return card;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        const SizedBox(height: 12),
        MomentumCard(v, finished: (v.state ?? widget.g['state']) == 'post', up: sidesInOrder(widget.g).$1, g: widget.g),
      ],
    );
  }
}

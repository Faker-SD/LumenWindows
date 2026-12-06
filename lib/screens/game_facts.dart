import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/match_data.dart';
import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/look.dart';
import 'match_momentum.dart';

/// Under the score beside the preview (the owner, 2026-12-06: fill the gap there, with the momentum): the run of
/// play, drawn as the match centre draws it. The match data is the match centre's own, read where it's kept, so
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

  @override
  Widget build(BuildContext context) {
    final v = _data;
    if (widget.hide || v == null || v.beats.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: MomentumCard(v, finished: (v.state ?? widget.g['state']) == 'post', up: sidesInOrder(widget.g).$1, g: widget.g),
    );
  }
}

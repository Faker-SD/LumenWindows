import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/match_data.dart';
import '../core/db.dart';
import '../ui/look.dart';

/// Under the score beside the preview (the owner, 2026-12-06: fill the gap there): the goals and red cards
/// side by side with their minute, possession as a bar, and where it's on. The match data is the match centre's
/// own, read where it's kept, so this costs no request. Nothing with a score while scores are hidden.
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

  Widget _moment(Moment m, bool home) {
    final icon = switch (m.kind) {
      'red' => Container(width: 9, height: 12, decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(2))),
      _ => const Icon(Icons.sports_soccer_rounded, size: 13),
    };
    final text = Text('${m.who ?? m.title} ${m.when}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: home ? TextAlign.left : TextAlign.right, style: ts(13, w: FontWeight.w600));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: home ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: home ? [icon, const SizedBox(width: 6), Flexible(child: text)] : [Flexible(child: text), const SizedBox(width: 6), icon],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final v = _data;
    final key = widget.hide || v == null ? const <Moment>[] : v.moments.where((m) => m.kind == 'score' || m.kind == 'red').where((m) => m.side != null).toList();
    final home = key.where((m) => m.side == 'home').toList(), away = key.where((m) => m.side == 'away').toList();
    final poss = widget.hide || v == null ? null : v.stats.where((x) => x.label.toLowerCase().contains('possession')).firstOrNull;
    final nets = '${g['networks'] ?? ''}'.trim();
    final rows = <Widget>[
      if (home.isNotEmpty || away.isNotEmpty)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final m in home.take(5)) _moment(m, true)])),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [for (final m in away.take(5)) _moment(m, false)])),
          ],
        ),
      if (poss != null) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            Text(poss.home, style: ts(12.5, w: FontWeight.w800)),
            Expanded(child: Center(child: Text('Ball possession', style: ts(11.5, c: Ink0.dim)))),
            Text(poss.away, style: ts(12.5, w: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 7,
            child: Row(
              children: [
                Expanded(flex: ((1 - poss.awayShare) * 1000).round().clamp(1, 999), child: const ColoredBox(color: Color(0xFFFF6A3D))),
                Expanded(flex: (poss.awayShare * 1000).round().clamp(1, 999), child: const ColoredBox(color: Color(0x44FFFFFF))),
              ],
            ),
          ),
        ),
      ],
      if (nets.isNotEmpty) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            const Icon(Icons.tv_rounded, size: 15, color: Ink0.dim),
            const SizedBox(width: 7),
            Expanded(child: Text('On $nets', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim))),
          ],
        ),
      ],
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Card0(pad: const EdgeInsets.fromLTRB(16, 12, 16, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)),
    );
  }
}

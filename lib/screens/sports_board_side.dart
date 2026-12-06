import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/brain/league_table.dart';
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'game_card.dart' show openGame;
import 'game_preview.dart';
import 'highlights.dart' show HighlightsCard, offersHighlights;
import 'sports_board.dart';

/// The board's right side: the game picked, large; Preview plays it here (the next channel when one won't),
/// Watch opens its page; where it's on; and its table, short, in the teams' colours, the two sides marked.
class BoardSide extends StatefulWidget {
  const BoardSide({super.key, required this.game, required this.colors, this.records = const {}});
  final Row0 game;
  final Map<String, String> records;

  /// Each team's colour by its name, from the day's games.
  final Map<String, String> colors;
  @override
  State<BoardSide> createState() => _BoardSideState();
}

class _BoardSideState extends State<BoardSide> {
  List<Feed>? _feeds;
  int _at = 0;
  bool _previewing = false;
  late final Stream<List<TableGroup>?>? _table = widget.game['kind'] == 'team' ? leagueTable('${widget.game['league']}', context.storeOnce.supportDir) : null;

  @override
  void initState() {
    super.initState();
    // the game picked previews here by itself, large (the owner, 2026-12-05); a finished one doesn't
    if (widget.game['state'] != 'post') WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _preview(quiet: true);
    });
  }

  void _preview({bool quiet = false}) {
    final f = _feeds ??= context.storeOnce.scout.feeds(widget.game, gameKeys(widget.game));
    if (f.isEmpty) {
      if (quiet) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('None of your channels carries ${gameTitle(widget.game)}.')));
      return;
    }
    setState(() {
      _at = 0;
      _previewing = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final id = '${g['id']}';
    final nets = '${g['networks'] ?? ''}';
    final f = _feeds;
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 54, 28, 40),
      children: [
        if (_previewing && f != null && _at < f.length) ...[
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: GamePreview(
                f[_at].id,
                key: ValueKey(f[_at].id),
                onFull: (_) => openGame(context, id),
                onClose: () => setState(() => _previewing = false),
                onFailed: () => setState(() {
                  if (_at + 1 < f.length && _at < 5) {
                    _at++;
                  } else {
                    _previewing = false;
                  }
                }),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 12),
            child: Row(
              children: [
                Text('WATCHING ON  ', style: ts(11, w: FontWeight.w800, c: Ink0.dim)),
                Expanded(child: Text(f[_at].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w700))),
                if (_at + 1 < f.length) Text('Also on ${f[_at + 1].title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, c: Ink0.dim)),
              ],
            ),
          ),
        ],
        // a finished game: its YouTube highlights where the preview would be, played right here, the table
        // still below (the owner, 2026-12-05)
        if (offersHighlights(g)) ...[
          AspectRatio(aspectRatio: 16 / 9, child: HighlightsCard(g, key: ValueKey('hl$id'))),
          const SizedBox(height: 12),
        ],
        GestureDetector(onDoubleTap: () => openGame(context, id), child: BoardCard(g, big: true, colors: widget.colors, records: widget.records)),
        if (nets.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(6, 10, 6, 0), child: Text('On $nets', style: ts(13, c: Ink0.dim))),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => openGame(context, id),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Watch · channels and details'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF6A3D), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _previewing ? () => setState(() => _previewing = false) : () => _preview(),
              icon: Icon(_previewing ? Icons.stop_rounded : Icons.picture_in_picture_alt_rounded),
              label: Text(_previewing ? 'Stop' : 'Preview'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18)),
            ),
          ],
        ),
        if (_table != null)
          StreamBuilder<List<TableGroup>?>(
            stream: _table,
            builder: (_, got) {
              final groups = got.data;
              if (groups == null || groups.isEmpty) return const SizedBox();
              final teams = {'${g['home']}', '${g['away']}'};
              final group = groups.firstWhere((x) => x.lines.any((l) => teams.contains(l.team)), orElse: () => groups.first);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
                    child: Text((group.title.isEmpty ? '${g['league']}' : group.title).toUpperCase(), style: ts(12, w: FontWeight.w800, c: Ink0.dim).copyWith(letterSpacing: 1)),
                  ),
                  _row(null, false),
                  for (final l in _around(group.lines, teams)) _row(l, teams.contains(l.team)),
                ],
              );
            },
          ),
      ],
    );
  }

  /// The top two and the places round the two sides.
  List<TableLine> _around(List<TableLine> t, Set<String> teams) {
    final keep = <int>{0, 1};
    for (var i = 0; i < t.length; i++) {
      if (!teams.contains(t[i].team)) continue;
      for (var k = i - 1; k <= i + 1; k++) {
        if (k >= 0 && k < t.length) keep.add(k);
      }
    }
    return [for (final i in keep.toList()..sort()) if (i < t.length) t[i]];
  }

  Widget _row(TableLine? l, bool ours) {
    final head = l == null;
    final hex = head ? null : widget.colors[l.team];
    final zone = head || l.zone == null ? null : int.tryParse(l.zone!.replaceFirst('#', ''), radix: 16);
    final c = head ? Ink0.dim : Ink0.text;
    Widget cell(String t, double w, {bool bold = false}) => SizedBox(width: w, child: Text(t, textAlign: TextAlign.end, style: ts(head ? 11 : 13, w: bold ? FontWeight.w900 : FontWeight.w600, c: c)));
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
      decoration: head
          ? null
          : BoxDecoration(
              gradient: hex == null ? null : BoardCard.fade(teamColor(hex, l.team)),
              color: hex == null ? Ink0.panel : null,
              borderRadius: BorderRadius.circular(10),
              border: ours ? Border.all(color: Colors.white, width: 1.5) : null,
            ),
      child: Row(
        children: [
          Container(width: 3, height: 16, color: zone == null ? Colors.transparent : Color(0xFF000000 | zone)),
          const SizedBox(width: 6),
          SizedBox(width: 24, child: Text(head ? '#' : '${l.rank}', style: ts(head ? 11 : 13, w: FontWeight.w800, c: c))),
          if (!head) ...[TeamCrest(l.logo, l.team, size: 18), const SizedBox(width: 8)],
          Expanded(child: Text(head ? 'TEAM' : l.team, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(head ? 11 : 13.5, w: FontWeight.w700, c: c))),
          cell(head ? 'P' : '${l.played}', 30),
          cell(head ? 'W' : '${l.won}', 28),
          cell(head ? 'D' : '${l.drawn}', 28),
          cell(head ? 'L' : '${l.lost}', 28),
          cell(head ? 'GD' : '${l.difference}', 38),
          cell(head ? 'PTS' : '${l.points}', 40, bold: true),
        ],
      ),
    );
  }
}

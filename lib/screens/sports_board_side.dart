import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'game_card.dart' show openGame;
import 'game_layout.dart' show GameBack;
import 'game_preview.dart';
import 'match_table.dart';
import 'highlights.dart' show HighlightsCard, offersHighlights;
import 'sports_board.dart';

/// The board's right side: the game picked, large; Preview plays it here (the next channel when one won't),
/// Watch opens its page; where it's on; and its table, short, in the teams' colours, the two sides marked.
class BoardSide extends StatefulWidget {
  const BoardSide({super.key, required this.game, required this.colors, this.records = const {}, this.preview = false, this.onStop});
  final Row0 game;

  /// Start its preview: the game was held down (the owner, 2026-12-06: a click only picks it).
  final bool preview;

  /// The preview stopped here, so the board forgets it.
  final VoidCallback? onStop;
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

  @override
  void initState() {
    super.initState();
    // previews only when held down (the owner, 2026-12-06), not on a click
    if (widget.preview) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _preview();
    });
  }

  @override
  void didUpdateWidget(BoardSide old) {
    super.didUpdateWidget(old);
    if (widget.preview && !old.preview) _preview();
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
      padding: const EdgeInsets.fromLTRB(4, 20, 28, 40),
      children: [
        // a small Back over the game picked (the owner, 2026-12-22)
        const Align(alignment: Alignment.centerLeft, child: GameBack(home: '/home')),
        const SizedBox(height: 4),
        if (_previewing && f != null && _at < f.length) ...[
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: GamePreview(
                f[_at].id,
                key: ValueKey(f[_at].id),
                onFull: (_) => openGame(context, id),
                onClose: () {
                  setState(() => _previewing = false);
                  widget.onStop?.call();
                },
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
              onPressed: _previewing
                  ? () {
                      setState(() => _previewing = false);
                      widget.onStop?.call();
                    }
                  : () => _preview(),
              icon: Icon(_previewing ? Icons.stop_rounded : Icons.picture_in_picture_alt_rounded),
              label: Text(_previewing ? 'Stop' : 'Preview'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18)),
            ),
          ],
        ),
        // the competition's table, the same one the game page's Table tab shows (the owner's photo, 2026-12-05:
        // the short one came out as a blank box)
        if ((g['kind'] ?? 'team') == 'team' && '${g['league'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 18),
          LeagueTablePart(key: ValueKey('t$id'), league: '${g['league']}', teams: {'${g['home']}', '${g['away']}'}, fallback: const SizedBox()),
        ],
      ],
    );
  }
}

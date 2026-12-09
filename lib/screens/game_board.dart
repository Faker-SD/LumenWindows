import 'package:flutter/material.dart';

import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'match_goals.dart';
import 'sports.dart';
import 'sports_row_card.dart' show RowCard, rowLook;

// Split from game.dart: the board at the top of a game's page.

/// The header: both teams, the score or start time, and following.
class GameBoard extends StatelessWidget {
  const GameBoard(this.g, {super.key, required this.hide, required this.onReveal});
  final Row0 g;
  final bool hide;
  final VoidCallback onReveal;

  Widget _team(BuildContext context, String? name, String? short, String? logo, String? key, String? won) {
    final s = context.store;
    final on = key != null && s.followed.contains(key);
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TeamCrest(logo, name ?? 'TBD', short: short, size: 76),
          const SizedBox(height: 10),
          Text(name ?? 'TBD', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(18, w: FontWeight.w600)),
          if (won != null) ...[const SizedBox(height: 2), Text(won, style: ts(13, c: Ink0.good))],
          const SizedBox(height: 10),
          // Beside the preview a team's half can be narrow, more so on a TV.
          if (key != null) FittedBox(fit: BoxFit.scaleDown, child: OnPlate(child: Tag(on ? 'Following' : 'Follow', on: on, icon: on ? Icons.star_rounded : Icons.star_outline_rounded, onTap: () => s.toggleFollow(key)))),
        ],
      ),
    );
  }

  // One team's half of the board, home or away.
  Widget _side(BuildContext context, String side, String? won) =>
      _team(context, g[side] as String?, g['${side}_short'] as String?, g['${side}_logo'] as String?, side == 'away' ? awayKey(g) : homeKey(g), won == side ? 'Won' : null);

  Widget _middle() {
    final start = g['start_at'] as int;
    if (timeUnset(g)) return Text('Time to be set', textAlign: TextAlign.center, style: ts(24, w: FontWeight.w600));
    if (g['state'] == 'pre') return Text(gameWhen(start), textAlign: TextAlign.center, style: ts(26, w: FontWeight.w600));
    if (hide) return Action0('Show score', icon: Icons.visibility_outlined, onTap: onReveal);
    if (g['kind'] == 'duel') {
      final sets = setLine(g);
      return Text(sets.isEmpty ? 'vs' : sets.replaceAll(' ', '    '), textAlign: TextAlign.center, style: ts(30, w: FontWeight.w600));
    }
    if (g['kind'] != null && g['kind'] != 'team') return Text('vs', style: ts(30, w: FontWeight.w600, c: Ink0.dim));
    final (left, right) = sidesInOrder(g);
    return Text('${g['${left}_score'] ?? '-'}  –  ${g['${right}_score'] ?? '-'}', style: ts(56, w: FontWeight.w600));
  }

  @override
  Widget build(BuildContext context) {
    final live = g['state'] == 'in';
    final start = g['start_at'] as int;
    final show = g['state'] != 'pre' && !hide;
    final status = switch (g['state']) {
      'in' => '${g['clock'] ?? 'Live'}',
      'post' => hide ? 'Finished' : '${g['clock'] ?? 'Final'}',
      _ => 'Not started',
    };
    final nets = '${g['networks'] ?? ''}';
    final field = g['kind'] == 'field';
    final head = [g['event'] ?? g['league'], if (g['kind'] == 'duel') g['round'], if (isDoubles(g)) 'Doubles'].whereType<String>().join(', ');
    final won = show ? g['winner'] as String? : null;
    if (!field && (g['kind'] == null || g['kind'] == 'team') && g['home'] != null && g['away'] != null && rowLook(context)) {
      return _rows(context, show, nets);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(22)),
      child: Stack(
        children: [
          if (g['kind'] == null || g['kind'] == 'team') ...[
            Positioned.fill(child: CrestWash(g['${sidesInOrder(g).$1}_logo'] as String?, g['${sidesInOrder(g).$2}_logo'] as String?)),
            Positioned.fill(child: ColoredBox(color: Ink0.bg.withValues(alpha: 0.5))),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(child: Text(head, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500, c: Ink0.dim))),
                    const SizedBox(width: 12),
                    if (live) ...[const LiveDot(size: 6), const SizedBox(width: 6)],
                    Text(status, style: ts(14, c: live ? Ink0.live : Ink0.dim)),
                  ],
                ),
                const SizedBox(height: 14),
                if (field)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        Text('${g['round'] ?? g['league']}', style: ts(34, w: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text(hide || g['leader'] == null ? gameWhen(start) : '${g['leader']}', style: ts(17, c: Ink0.dim)),
                      ],
                    ),
                  )
                else
                  Row(
                    children: [
                      _side(context, sidesInOrder(g).$1, won),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 180), child: Center(child: _middle())),
                      ),
                      _side(context, sidesInOrder(g).$2, won),
                    ],
                  ),
                if (show && !field && soccerGame(g)) GoalsLine(g),
                if (nets.isNotEmpty) ...[const SizedBox(height: 14), Text('Broadcast on $nets', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim))],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The board's 'rows' look (the owner, 2026-12-08): the phone's dark card, larger, with Follow by each name.
  Widget _rows(BuildContext context, bool show, String nets) {
    final s = context.store;
    Widget follow(String side) {
      final key = side == 'away' ? awayKey(g) : homeKey(g);
      if (key == null) return const SizedBox.shrink();
      final on = s.followed.contains(key);
      return FittedBox(child: Tag(on ? 'Following' : 'Follow', on: on, icon: on ? Icons.star_rounded : Icons.star_outline_rounded, onTap: () => s.toggleFollow(key)));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      RowCard(g, scale: 1.3, button: false, hide: hide, onReveal: onReveal, extra: follow),
      if (show && soccerGame(g)) GoalsLine(g),
      if (nets.isNotEmpty) ...[const SizedBox(height: 10), Text('Broadcast on $nets', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(13, c: Ink0.dim))],
    ]);
  }
}


// Split from game.dart: the games beside and under a game's page.

// Beside the preview, so its title sits level with the top of the row.
Widget gameOnNow(Iterable<Row0> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Also on now', style: ts(20, w: FontWeight.w600))),
      for (final o in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: SizedBox(height: GameCard.height, child: GameCard(o))),
    ],
  );

Widget gameList(String title, List<Row0> list) => list.isEmpty
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Section(title),
            for (final o in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: SizedBox(height: GameCard.height, child: GameCard(o))),
          ],
        );

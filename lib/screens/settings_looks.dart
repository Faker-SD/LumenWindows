import 'package:flutter/material.dart';

import '../core/data/look_data.dart' show cleanNamesPref, groupVariantsPref;
import '../core/data/sports_data.dart';
import '../ui/look.dart';
import 'guide.dart' show guideSizes;
import 'guide_grid.dart' show GuideStyle;
import 'source_page.dart' show SettingLine;
import 'sports_board_card.dart';
import 'sports_board_sort.dart';
import 'sports_look_key.dart';
import 'sports_row_card.dart';

// Settings' looks (the owner, 2026-12-22): Sports and Live TV each get one, first in their part, as Movies has, with
// a preview at the top that changes as you pick, the same way on the PC, the phone and the TV.

/// The preview at the top of a look: a box that redraws as each choice changes.
class LookPreview extends StatelessWidget {
  const LookPreview({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ink0.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: Ink0.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PREVIEW', style: ts(11.5, w: FontWeight.w700, c: Ink0.dim)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}

/// Sports look: the page (board or classic), the cards, one or two a row, and the order on the board.
class SportsLookSection extends StatelessWidget {
  const SportsLookSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final board = s.pref(SportsLookKey.page) != 'classic', rows = s.pref(SportsLookKey.cards) == 'rows', two = s.pref(SportsLookKey.cols) == '2';
    final b = s.board();
    // a real game of today's, so the preview shows what Sports will
    final g = [...b.live, ...b.later, ...b.finished, ...b.soon].firstOrNull;
    Widget card() => g == null ? const SizedBox.shrink() : (rows ? RowCard(g, button: false) : BoardCard(g, narrow: two));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LookPreview(
          child: g == null
              ? Text('A game shows here once the schedule has today\'s games.', style: ts(14, c: Ink0.dim))
              : two
              ? Row(children: [Expanded(child: card()), const SizedBox(width: 10), Expanded(child: card())])
              : card(),
        ),
        Group0(
          children: [
            SettingLine(
              'Sports page',
              note: 'The board lists the games one under another, with a preview at the side. Classic has rows for each sport.',
              trailing: Picker0<bool>(items: const {true: 'Board', false: 'Classic'}, value: board, onPick: (v) => s.setPref(SportsLookKey.page, v ? 'board' : 'classic')),
            ),
            SettingLine(
              'Cards',
              note: 'Every scoreboard in Lumen takes this look.',
              trailing: Picker0<bool>(items: const {false: 'Teams\' colours', true: 'Dark rows'}, value: rows, onPick: (v) => s.setPref(SportsLookKey.cards, v ? 'rows' : 'colors')),
            ),
            SettingLine(
              'Games a row',
              note: 'On the board.',
              trailing: Picker0<bool>(items: const {false: 'One', true: 'Two'}, value: two, onPick: (v) => s.setPref(SportsLookKey.cols, v ? '2' : '1')),
            ),
            SettingLine(
              'Order on the board',
              below: Wrap(spacing: 6, runSpacing: 6, children: [for (final e in boardSorts.entries) Tag(e.value.$1, on: e.key == boardSort(s), onTap: () => s.setPref(boardSortPref, e.key))]),
            ),
          ],
        ),
      ],
    );
  }
}

/// Live TV look: the guide (grid or list, row height, what each row shows) and how channel names read.
class LiveLookSection extends StatelessWidget {
  const LiveLookSection({super.key});

  Widget _flip(BuildContext context, String pref, String label, bool on) => Tag(label, on: on, onTap: () => context.storeOnce.setPref(pref, on ? '0' : '1'));

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final look = GuideStyle(s);
    final size = guideSizes.containsKey(s.pref('guide.size')) ? s.pref('guide.size')! : 'Standard';
    final list = s.pref('guide.view') == 'list';
    final clean = s.pref(cleanNamesPref) != '0';
    final tall = guideSizes[size]!;
    // a made-up channel, drawn with the choices below
    Widget row(int n, String raw, String name, String now, String next, bool sport) => Container(
      height: tall,
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(color: Ink0.raised, borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          if (look.numbers) SizedBox(width: 30, child: Text('$n', style: ts(13, c: Ink0.dim))),
          if (look.logos) Container(width: 34, height: 24, margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(color: Ink0.line, borderRadius: BorderRadius.circular(5)), alignment: Alignment.center, child: Text(name[0], style: ts(13, w: FontWeight.w700))),
          SizedBox(width: 150, child: Text(clean ? name : raw, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w600))),
          Expanded(
            child: Row(
              children: [
                if (look.sports && sport) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.sports_soccer_rounded, size: 15, color: context.accent)),
                Flexible(child: Text(now, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
                if (look.timeLeft) Text('  ·  25 min left', style: ts(13, c: Ink0.dim)),
              ],
            ),
          ),
          if (!list) Expanded(child: Text(next, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim))),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LookPreview(
          child: Column(
            children: [
              row(7, 'US| SPORTS ONE FHD VIP', 'Sports One', 'Real Madrid vs Barcelona', 'Match of the Day', true),
              row(12, 'UK: NEWS 24 HD', 'News 24', 'The World Tonight', 'Weather', false),
            ],
          ),
        ),
        Group0(
          children: [
            SettingLine('Guide layout', note: 'Grid shows the schedule across time. List shows one row per channel with what is on now and next.', trailing: Picker0<bool>(items: const {false: 'Grid', true: 'List'}, value: list, onPick: (v) => s.setPref('guide.view', v ? 'list' : 'grid'))),
            SettingLine('Guide rows', note: 'How tall each channel is in the grid.', trailing: Picker0<String>(items: {for (final n in guideSizes.keys) n: n}, value: size, onPick: (v) => s.setPref('guide.size', v))),
            SettingLine(
              'Guide style',
              note: 'What each row and programme shows.',
              below: Wrap(spacing: 6, runSpacing: 6, children: [_flip(context, 'guide.numbers', 'Channel numbers', look.numbers), _flip(context, 'guide.logos', 'Channel logos', look.logos), _flip(context, 'guide.left', 'Time left', look.timeLeft), _flip(context, 'guide.sports', 'Mark sports', look.sports)]),
            ),
            SettingLine('Clean up channel names', note: 'Takes country prefixes and tags like VIP off channel names. Turn it off to see them as your provider sent them.', trailing: Switch(value: clean, onChanged: (v) => s.setPref(cleanNamesPref, v ? '1' : '0'))),
            SettingLine('Group channel copies', note: 'Shows the UHD, FHD, HD and SD copies of a channel as one row, on the best copy. The player can still reach the others.', trailing: Switch(value: s.pref(groupVariantsPref) == '1', onChanged: (v) => s.setPref(groupVariantsPref, v ? '1' : '0'))),
          ],
        ),
      ],
    );
  }
}

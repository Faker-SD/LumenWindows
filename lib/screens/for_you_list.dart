import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/for_you_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'for_you_add.dart';
import 'for_you_setup.dart';

/// Live's list when For You is picked: Live's own rows, under a heading for
/// each part, and the guesses at the end with why each is only a guess. A
/// guess never plays from Ch + and -; it waits for the person to pick it.
class ForYouList extends StatelessWidget {
  const ForYouList({super.key, required this.total, required this.rowAt, required this.tile, required this.scroll});
  final int total;
  final Row0? Function(int i) rowAt;
  /// [guess] rows must not start anything when focus merely rests on them.
  final Widget Function(Row0 c, {bool guess}) tile;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final parts = s.forYouParts();
    final maybe = s.channelRows([for (final r in s.forYouMaybe()) r['id'] as String]);
    final why = {for (final r in s.forYouMaybe()) r['id']: r['why'] as String?};
    final noPlace = s.forYouPlace == null;
    final lead = 1 + (noPlace ? 1 : 0);
    final tail = maybe.isEmpty ? 0 : maybe.length;
    if (total == 0 && maybe.isEmpty) {
      return Blank(
        noPlace ? 'Tell Vesper where you live' : 'Nothing for you yet',
        noPlace ? 'Your local stations, sports channels and the big national ones gather here.' : 'None of your sources carry the channels For You looks for. Add any channels you like.',
        action: noPlace ? Action0('Set up For You', main: true, onTap: () => showForYouSetup(context)) : Action0('Add channels', main: true, icon: Icons.add_rounded, onTap: () => showAddToForYou(context)),
      );
    }
    String? labelAt(int i) {
      final c = i < 0 || i >= total ? null : rowAt(i);
      return c == null ? null : parts[c['id']]?.label;
    }

    return ListView.builder(
      controller: scroll,
      padding: tvListPad.add(const EdgeInsets.symmetric(horizontal: 8)),
      itemCount: lead + total + tail,
      itemBuilder: (_, k) {
        if (k == 0) return const _Tools();
        if (k < lead) return const _PlacePrompt();
        final i = k - lead;
        if (i < total) {
          final c = rowAt(i);
          if (c == null) return const SizedBox.shrink();
          final label = labelAt(i);
          final head = label != null && label != labelAt(i - 1);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [if (head) _Heading(label), tile(c)]);
        }
        final m = maybe[i - total];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i == total) const _Heading('Maybe for you', note: 'Vesper is not sure about these. Keep the ones that are yours.'),
            tile(m, guess: true),
            _Guess(id: m['id'] as String, why: why[m['id']] ?? 'Vesper could not tell where this station is from.'),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.note});
  final String text;
  final String? note;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: ts(13.5, w: FontWeight.w600, c: context.accent)),
        if (note != null) ...[const SizedBox(height: 2), Text(note!, style: ts(12.5, c: Ink0.faint))],
      ],
    ),
  );
}

// Above For You: add channels, or change where you live.
class _Tools extends StatelessWidget {
  const _Tools();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        Tag('Add channels', icon: Icons.add_rounded, onTap: () => showAddToForYou(context)),
        Tag('Where you live', icon: Icons.near_me_rounded, onTap: () => showForYouSetup(context)),
      ],
    ),
  );
}

class _PlacePrompt extends StatelessWidget {
  const _PlacePrompt();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
    child: Card0(
      pad: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      radius: 13,
      child: Row(
        children: [
          Icon(Icons.near_me_rounded, size: 18, color: context.accent),
          const SizedBox(width: 10),
          Expanded(child: Text('Tell Vesper where you live, and your local stations come first.', style: ts(13.5, c: Ink0.dim))),
          const SizedBox(width: 10),
          Tag('Set up', onTap: () => showForYouSetup(context)),
        ],
      ),
    ),
  );
}

class _Guess extends StatelessWidget {
  const _Guess({required this.id, required this.why});
  final String id;
  final String why;
  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 0, 8, 8),
      child: Row(
        children: [
          Expanded(child: Text(why, style: ts(12.5, c: Ink0.faint))),
          const SizedBox(width: 8),
          Tag('Keep', icon: Icons.check_rounded, onTap: () => s.addToForYou(id)),
          const SizedBox(width: 6),
          Tag('Not mine', onTap: () => s.removeFromForYou(id)),
        ],
      ),
    );
  }
}

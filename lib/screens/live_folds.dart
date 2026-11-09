import 'package:flutter/material.dart';

import '../core/data/group_folds.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import '../ui/net_image.dart';
import '../ui/tv.dart';

/// Which folds are open, for this run only: every fold starts closed.
final openFolds = <String>{};

/// A country's flag, or its code where there is no flag picture.
class FlagMark extends StatelessWidget {
  const FlagMark(this.country, {super.key, this.size = 18});
  final Country country;
  final double size;

  @override
  Widget build(BuildContext context) {
    final code = Center(child: Text(country.key.toUpperCase(), style: ts(size * 0.5, w: FontWeight.w700, c: Ink0.dim)));
    final url = flagUrl(country.flag);
    return SizedBox(
      width: size * 1.4,
      height: size,
      child: url == null ? code : NetImage(url, fit: BoxFit.contain, cacheWidth: (size * 3).round(), failed: code),
    );
  }
}

/// The mark at the front of a fold's row.
Widget foldMark(Fold fold, {double size = 17, Color color = Ink0.dim}) => switch (fold.kind) {
  FoldKind.country => FlagMark(fold.country!, size: size),
  FoldKind.allDay => Icon(Icons.schedule_rounded, size: size, color: color),
  FoldKind.relax => Icon(Icons.spa_outlined, size: size, color: color),
  FoldKind.tag => Icon(Icons.sell_outlined, size: size, color: color),
};

/// A fold in the side list: its mark, its name in capitals, its channel count
/// and an arrow that says whether it is open.
class FoldShelf extends StatelessWidget {
  const FoldShelf(this.fold, {super.key, required this.open, required this.on, required this.onTap});
  final Fold fold;
  final bool open;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Card0(
      onTap: onTap,
      // On release: a press may be the start of a drag.
      radius: 9,
      color: on ? context.accent.withValues(alpha: 0.2) : Colors.transparent,
      hoverColor: on ? context.accent.withValues(alpha: 0.26) : Ink0.panel,
      pad: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 24, child: Center(child: foldMark(fold, color: on ? context.accent : Ink0.dim))),
          const SizedBox(width: 8),
          Expanded(child: Text(fold.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w600).copyWith(letterSpacing: 0.4))),
          const SizedBox(width: 6),
          Text('${fold.channels}', style: ts(12.5, c: on ? Ink0.dim : Ink0.faint)),
          const SizedBox(width: 2),
          Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 17, color: Ink0.faint),
        ],
      ),
    ),
  );
}

/// Picks a group's country by hand, or goes back to reading its name.
Future<void> showPickCountry(BuildContext context, String group) async {
  final s = context.storeOnce;
  final now = s.pickedCountries[group];
  final picked = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Country for ${plainLabel(group)}', style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 380,
        height: 460,
        child: TvStart(
          child: ListView(
            children: [
              _CountryRow(label: 'Automatic, from the name', on: now == null, onTap: () => Navigator.pop(c, '*')),
              _CountryRow(label: 'No country', on: now == '', onTap: () => Navigator.pop(c, '')),
              for (final k in [...countries]..sort((a, b) => a.name.compareTo(b.name)))
                _CountryRow(label: k.name, country: k, on: now == k.key, onTap: () => Navigator.pop(c, k.key)),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
    ),
  );
  if (picked == null) return;
  s.pickCountry(group, picked == '*' ? null : picked);
}

class _CountryRow extends StatelessWidget {
  const _CountryRow({required this.label, required this.on, required this.onTap, this.country});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Country? country;

  @override
  Widget build(BuildContext context) => Card0(
    onTap: onTap,
    radius: 9,
    color: on ? context.accent.withValues(alpha: 0.2) : Colors.transparent,
    pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    child: Row(
      children: [
        SizedBox(width: 26, child: country == null ? const Icon(Icons.auto_awesome_rounded, size: 17, color: Ink0.dim) : FlagMark(country!, size: 16)),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: ts(14.5, w: on ? FontWeight.w600 : FontWeight.w400))),
        if (on) Icon(Icons.check_rounded, size: 18, color: context.accent),
      ],
    ),
  );
}

/// A logo with its country's flag on the bottom-right corner, or the logo alone.
class FlagCorner extends StatelessWidget {
  const FlagCorner(this.country, {super.key, required this.child});
  final Country? country;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final k = country;
    if (k == null || k.flag == null) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -4,
          bottom: -3,
          child: DecoratedBox(
            decoration: BoxDecoration(color: Ink0.solidRaised, borderRadius: BorderRadius.circular(3)),
            child: Padding(padding: const EdgeInsets.all(1.5), child: FlagMark(k, size: 10)),
          ),
        ),
      ],
    );
  }
}

/// A provider's marking row, such as `###### UK ######`, drawn as a heading
/// over the channels after it rather than as a channel.
class LiveDividerRow extends StatelessWidget {
  const LiveDividerRow(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final text = name.replaceAll(RegExp(r'[#=\-*~_+|.]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final country = text.isEmpty ? null : countryOf(text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Row(
        children: [
          if (country != null) ...[FlagMark(country, size: 14), const SizedBox(width: 8)],
          Text((country?.name ?? text).toUpperCase(), style: ts(12.5, w: FontWeight.w700, c: Ink0.dim).copyWith(letterSpacing: 0.6)),
          const SizedBox(width: 10),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

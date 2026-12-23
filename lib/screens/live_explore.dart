import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/explore_data.dart';
import '../ui/art.dart';
import '../ui/look.dart';

/// The explorer: a provider's groups sorted by country and by what they hold,
/// so every country's sports, or France's films, show as one list, each
/// channel once on its best copy. The choice can be kept as a group of your
/// own that fills itself again each time it opens.
Future<void> showExplore(BuildContext context, ValueChanged<ChannelView> onPick) => showDialog<void>(
  context: context,
  builder: (_) => Dialog(
    backgroundColor: Ink0.solid,
    insetPadding: const EdgeInsets.all(40),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980, maxHeight: 860), child: _Explore(onPick)),
  ),
);

class _Explore extends StatefulWidget {
  const _Explore(this.onPick);
  final ValueChanged<ChannelView> onPick;
  @override
  State<_Explore> createState() => _ExploreState();
}

class _ExploreState extends State<_Explore> {
  late final List<ExploreGroup> _groups = context.storeOnce.exploreGroups();
  final _countries = <String>{};
  final _kinds = <String>{};
  bool _except = false;

  ExploreChoice get _choice => ExploreChoice(countries: _countries, kinds: _kinds, except: _except);

  Widget _flag(Country? c) {
    final url = c?.flagUrl;
    if (url == null) return const Icon(Icons.public_rounded, size: 16, color: Ink0.dim);
    return SizedBox(width: 20, height: 14, child: Art(url, cache: 60, fit: BoxFit.contain, fallback: const SizedBox()));
  }

  Widget _chip(Widget? lead, String label, int n, bool on, VoidCallback onTap) => Material(
    color: on ? context.accent : Ink0.raised,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (lead != null) ...[lead, const SizedBox(width: 7)],
          Text(label, style: ts(14, w: FontWeight.w600, c: on ? Colors.black : Ink0.text)),
          const SizedBox(width: 6),
          Text('$n', style: ts(12.5, c: on ? Colors.black54 : Ink0.faint)),
        ]),
      ),
    ),
  );

  Widget _head(String t, {Widget? after}) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 18, 0, 10),
    child: Row(children: [Text(t.toUpperCase(), style: ts(12.5, w: FontWeight.w700, c: Ink0.dim).copyWith(letterSpacing: 1)), const Spacer(), ?after]),
  );

  @override
  Widget build(BuildContext context) {
    // Countries by how many channels they hold, those with no tag last.
    final byCountry = <String, (Country?, int)>{};
    for (final g in _groups) {
      final k = g.country?.code ?? '';
      final had = byCountry[k];
      byCountry[k] = (g.country, (had?.$2 ?? 0) + g.count);
    }
    final countries = byCountry.entries.toList()..sort((a, b) => a.key.isEmpty ? 1 : (b.key.isEmpty ? -1 : b.value.$2.compareTo(a.value.$2)));
    // Kinds counted within the countries chosen, so the numbers say what a press gives.
    final inCountry = [for (final g in _groups) if (ExploreChoice(countries: _countries, except: _except).takes(g)) g];
    int kindCount(String k) => inCountry.where((g) => g.kinds.contains(k)).fold(0, (t, g) => t + g.count);
    final picked = [for (final g in _groups) if (_choice.takes(g)) g];
    final total = picked.fold(0, (t, g) => t + g.count);
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [Expanded(child: Text('Explore channels', style: ts(24, w: FontWeight.w700))), IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded))]),
          Text('Your groups, sorted by country and by what they hold. Pick any of each.', style: ts(14, c: Ink0.dim)),
          Expanded(
            child: ListView(
              children: [
                _head('What', after: _kinds.isEmpty ? null : TextButton(onPressed: () => setState(_kinds.clear), child: const Text('Clear'))),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final k in channelKinds)
                    if (kindCount(k) > 0) _chip(null, k, kindCount(k), _kinds.contains(k), () => setState(() => _kinds.contains(k) ? _kinds.remove(k) : _kinds.add(k))),
                ]),
                _head(
                  'Countries',
                  after: Row(mainAxisSize: MainAxisSize.min, children: [
                    Tag('Only these', on: !_except, onTap: () => setState(() => _except = false)),
                    const SizedBox(width: 6),
                    Tag('All but these', on: _except, onTap: () => setState(() => _except = true)),
                    if (_countries.isNotEmpty) TextButton(onPressed: () => setState(_countries.clear), child: const Text('Clear')),
                  ]),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in countries) _chip(_flag(e.value.$1), e.value.$1?.name ?? 'No country in the name', e.value.$2, _countries.contains(e.key), () => setState(() => _countries.contains(e.key) ? _countries.remove(e.key) : _countries.add(e.key))),
                ]),
                _head('Groups this takes'),
                Text(picked.isEmpty ? 'None.' : [for (final g in picked.take(60)) g.name].join('  ·  ') + (picked.length > 60 ? '  ·  and ${picked.length - 60} more' : ''), style: ts(13, c: Ink0.faint).copyWith(height: 1.5)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text('${picked.length} groups · up to $total channels, each once on its best copy', style: ts(13.5, c: Ink0.dim))),
              TextButton.icon(
                onPressed: picked.isEmpty
                    ? null
                    : () {
                        final s = context.storeOnce;
                        final id = s.saveExplore(_choice);
                        Navigator.of(context).pop();
                        widget.onPick(ChannelView(myGroup: id));
                      },
                icon: const Icon(Icons.bookmark_add_rounded),
                label: const Text('Keep as a group'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: picked.isEmpty
                    ? null
                    : () {
                        final where = context.storeOnce.exploreWhere(_choice);
                        Navigator.of(context).pop();
                        widget.onPick(ChannelView(where: where));
                      },
                icon: const Icon(Icons.live_tv_rounded),
                label: const Text('Show channels'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A fold's mark in a list: its country's flag, a clock for 24/7, or a globe.
Widget foldMark(Fold f, {bool small = false, double? size}) {
  final url = f.flagUrl;
  if (url != null) return SizedBox(width: small ? 18 : 22, height: small ? 12 : 15, child: Art(url, cache: 66, fit: BoxFit.contain, fallback: const SizedBox()));
  if (f.country == null) return Icon(Icons.schedule_rounded, size: small ? 15 : 17, color: Ink0.dim);
  return regionMark(f.key, size: size ?? (small ? 13 : 15));
}

/// A region with no flag: its part of the globe, as on the TV (the owner, 2026-12-22): the Americas for Latin
/// America, an island for the Caribbean, a mosque for Arabic, Africa and Europe, Asia, the world.
Widget regionMark(String code, {double size = 15}) {
  final mark = switch (code) {
    'LAT' => '\u{1F30E}',
    'CRB' => '\u{1F3DD}\u{FE0F}',
    'AR' => '\u{1F54C}',
    'AF' || 'EXYU' || 'EU' => '\u{1F30D}',
    'ASIA' => '\u{1F30F}',
    _ => '\u{1F310}',
  };
  return Text(mark, style: TextStyle(fontSize: size, height: 1.1));
}


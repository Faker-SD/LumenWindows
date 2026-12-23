import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/data/explore_data.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/shelf.dart';
import 'live_explore.dart' show regionMark;
import 'live_side.dart' show liveOpenCountry;

// Home's Browse by Country, as the phone's (the owner, 2026-12-22: under Discover on the PC too): a card for each
// country your Live TV lists have, in Live TV's order, each opening Live TV on that country's channels.

/// Counted at most every 30 seconds: counting every channel is a scan of the whole list.
DateTime? _at;
List<(Country, int)> _kept = const [];

List<(Country, int)> _counted(Store s) {
  final now = DateTime.now();
  if (_at != null && now.difference(_at!) < const Duration(seconds: 30)) return _kept;
  _at = now;
  final groups = s.categories('live');
  s.rankGroups(groups);
  final byCountry = <String, (Country, int)>{};
  for (final (f, mine) in foldGroups(groups)) {
    final c = f?.country;
    if (c == null) continue;
    final n = mine.fold<int>(0, (t, x) => t + ((x['n'] as int?) ?? 0));
    byCountry[c.code] = (c, (byCountry[c.code]?.$2 ?? 0) + n);
  }
  // in Live TV's order, as its side lists them (the owner, 2026-12-22: France, Arabic, Spain… as there)
  return _kept = byCountry.values.where((e) => e.$2 > 0).toList();
}

class LiveCountriesRow extends StatelessWidget {
  const LiveCountriesRow({super.key, this.title});
  final String? title;

  @override
  Widget build(BuildContext context) {
    final list = _counted(context.store);
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Shelf.gutter, 26, Shelf.gutter, 12),
          child: Row(
            children: [
              Text(title ?? 'Browse by Country', style: ts(21, w: FontWeight.w800)),
              const Spacer(),
              TextButton(onPressed: () => context.go('/live'), child: Text('See ${list.length} countries', style: ts(14, c: context.accent))),
            ],
          ),
        ),
        SizedBox(
          height: 96,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad}),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Shelf.gutter),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (c, i) {
                final (country, n) = list[i];
                return SizedBox(
                  width: 128,
                  child: Card0(
                    onTap: () {
                      context.go('/live');
                      // once Live TV is there: that country picked in its side, its channels listed
                      WidgetsBinding.instance.addPostFrameCallback((_) => liveOpenCountry.value = country.code);
                    },
                    radius: 14,
                    pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 40,
                          height: 28,
                          child: country.flagUrl == null
                              ? Center(child: regionMark(country.code, size: 26))
                              : ClipRRect(borderRadius: BorderRadius.circular(3), child: Art(country.flagUrl!, cache: 120, fit: BoxFit.cover, fallback: const Icon(Icons.public_rounded, size: 24, color: Ink0.dim))),
                        ),
                        const SizedBox(height: 8),
                        Text(country.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w700)),
                        Text('$n channels', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, c: Ink0.dim)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

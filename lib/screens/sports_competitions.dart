import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/sources/normalize.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/net_image.dart';
import '../ui/tv.dart';
import 'game_card.dart' show sportIcon;

/// Choose competitions (the owner's ask, 2026-12-02): a sport, then its competitions,
/// each one ticked to follow it on Sports or not. The usual ones start ticked, the
/// rest, like LaLiga 2, Copa MX or Liga BetPlay, start off.
Future<void> showChooseCompetitions(BuildContext context, {String? sport}) =>
    showDialog<void>(context: context, builder: (_) => _Competitions(sport));

class _Competitions extends StatefulWidget {
  const _Competitions(this.first);
  final String? first;
  @override
  State<_Competitions> createState() => _CompetitionsState();
}

class _CompetitionsState extends State<_Competitions> {
  static final _sports = [for (final l in leagueList) l.sport].toSet().toList();
  late String _sport = widget.first != null && _sports.contains(widget.first) ? widget.first! : 'Soccer';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final words = norm(_query).split(' ').where((w) => w.isNotEmpty).toList();
    final shown = [
      for (final l in leagueList)
        if (words.isEmpty ? l.sport == _sport : words.every(norm('${l.name} ${l.sport}').contains)) l,
    ];
    final on = shown.where((l) => s.leagueChosen(l.name)).length;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 720,
        height: 620,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Choose competitions', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Tick the ones you want on Sports. Only those are asked for scores and schedules.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 14),
              TvField(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  style: ts(14.5),
                  decoration: const InputDecoration(isDense: true, hintText: 'Find a competition', prefixIcon: Icon(Icons.search_rounded, size: 18)),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (words.isEmpty) ...[
                      SizedBox(
                        width: 170,
                        child: ListView(
                          padding: tvListPad,
                          children: [
                            for (final sp in _sports)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Card0(
                                  onTap: () => setState(() => _sport = sp),
                                  radius: 9,
                                  color: sp == _sport ? Ink0.hover : Colors.transparent,
                                  hoverColor: sp == _sport ? Ink0.hover : Ink0.panel,
                                  pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  child: Row(
                                    children: [
                                      Icon(sportIcon(sp), size: 18, color: sp == _sport ? context.accent : Ink0.dim),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(sp, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: sp == _sport ? FontWeight.w600 : FontWeight.w400))),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(words.isEmpty ? _sport : 'Found', style: ts(16, w: FontWeight.w600))),
                              Text('$on of ${shown.length} on', style: ts(13, c: Ink0.dim)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: shown.isEmpty
                                ? Text('Nothing matches that.', style: ts(14, c: Ink0.dim))
                                : ListView(
                                    padding: tvListPad,
                                    children: [for (final l in shown) _row(s, l)],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Done', style: ts(14.5, w: FontWeight.w500, c: context.accent))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(Store s, League l) {
    final chosen = s.leagueChosen(l.name);
    final mark = leagueMark(l.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Card0(
        onTap: () => setState(() => s.setLeagueChosen(l.name, !chosen)),
        radius: 9,
        color: Colors.transparent,
        hoverColor: Ink0.panel,
        pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: mark == null ? Icon(sportIcon(l.sport), size: 18, color: Ink0.dim) : NetImage(mark, fit: BoxFit.contain, failed: Icon(sportIcon(l.sport), size: 18, color: Ink0.dim)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5))),
            ExcludeFocus(
              child: Checkbox(value: chosen, onChanged: (v) => setState(() => s.setLeagueChosen(l.name, v ?? false))),
            ),
          ],
        ),
      ),
    );
  }
}

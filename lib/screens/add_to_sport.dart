import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'game_card.dart' show sportIcon;

/// From a channel's right click on Live: add it to the competitions it shows,
/// so it is in the feeds of every game in them. This is the same pin as Pin
/// to a competition on a game's page.
Future<void> showAddToSport(BuildContext context, Row0 c) => showDialog<void>(context: context, builder: (_) => _AddToSport(c));

class _AddToSport extends StatefulWidget {
  const _AddToSport(this.c);
  final Row0 c;
  @override
  State<_AddToSport> createState() => _AddToSportState();
}

class _AddToSportState extends State<_AddToSport> {
  String? _sport;

  String get _id => widget.c['id'] as String;

  // Sports with competitions to add to, in the order of the Sports page.
  static final _sports = [for (final s in sports) if (leagueList.any((l) => l.sport == s)) s];

  // A Card0 and Tags, rather than InkWell and chips, so a remote's focus shows.
  Widget _league(String league, String sport, bool on, {String? note}) => Card0(
    radius: 10,
    color: Colors.transparent,
    pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    onTap: () => setState(() => context.storeOnce.setPinned(league, _id, !on)),
    child: Row(
      children: [
        // The competition's logo, else its sport's icon; its country's flag after the name.
        SizedBox.square(
          dimension: 24,
          child: Art(leagueLogo(league), cache: 72, fit: BoxFit.contain, fallback: Icon(sportIcon(sport), size: 19, color: on ? context.accent : Ink0.dim)),
        ),
        const SizedBox(width: 12),
        // The name and flag take the room between, so every row's end lines up.
        Expanded(
          child: Row(
            children: [
              Flexible(child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: on ? FontWeight.w600 : FontWeight.w500))),
              if (leagueFlag(league) case final flag?) ...[
                const SizedBox(width: 8),
                SizedBox(width: 20, height: 14, child: ClipRRect(borderRadius: BorderRadius.circular(2), child: Art(flag, cache: 60, fit: BoxFit.cover, fallback: const SizedBox()))),
              ],
            ],
          ),
        ),
        if (note != null) ...[Text(note, style: ts(13, c: Ink0.faint)), const SizedBox(width: 10)],
        Icon(on ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded, size: 20, color: on ? context.accent : Ink0.dim),
      ],
    ),
  );

  Widget _chip(String sport) => Tag(sport, on: sport == _sport, icon: sportIcon(sport), onTap: () => setState(() => _sport = sport));

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    bool pinned(String league) => s.pinnedChannels(league).contains(_id);
    // Competitions with a game on now come first: the usual reason to add a channel.
    final live = <String, ({String sport, int games})>{};
    for (final g in s.board().live) {
      final league = '${g['league'] ?? ''}';
      if (league.isEmpty) continue;
      final had = live[league];
      live[league] = (sport: '${g['sport'] ?? had?.sport ?? ''}', games: (had?.games ?? 0) + 1);
    }
    final mine = [for (final l in leagueList) if (pinned(l.name)) l];
    final sport = _sport ?? (mine.isNotEmpty ? mine.first.sport : (live.isNotEmpty ? live.values.first.sport : 'Soccer'));
    _sport ??= _sports.contains(sport) ? sport : _sports.first;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 520,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add to sports', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                '${widget.c['label'] ?? widget.c['title'] ?? ''} goes in the feeds of every game in the competitions you pick. Press one again to take it out.',
                style: ts(14, c: Ink0.dim),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: TvStart(
                  child: ListView(
                  shrinkWrap: true,
                  padding: tvListPad,
                  children: [
                    if (live.isNotEmpty) ...[
                      Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 4), child: Text('On now', style: ts(13, w: FontWeight.w600, c: Ink0.dim))),
                      for (final MapEntry(:key, :value) in live.entries)
                        _league(key, value.sport, pinned(key), note: value.games == 1 ? '1 game live' : '${value.games} games live'),
                      const SizedBox(height: 10),
                    ],
                    Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 8), child: Text('All competitions', style: ts(13, w: FontWeight.w600, c: Ink0.dim))),
                    Wrap(spacing: 8, runSpacing: 8, children: [for (final x in _sports) _chip(x)]),
                    const SizedBox(height: 8),
                    for (final l in leagueList.where((l) => l.sport == _sport)) _league(l.name, l.sport, pinned(l.name)),
                  ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Action0('Done', main: true, onTap: () => Navigator.of(context).pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

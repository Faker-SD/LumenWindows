import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/alert_data.dart';
import '../core/data/sports_data.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// Favorite sports and followed teams, plus a search to add more.
class TeamsDialog extends StatefulWidget {
  const TeamsDialog({super.key});
  @override
  State<TeamsDialog> createState() => _TeamsDialogState();
}

class _TeamsDialogState extends State<TeamsDialog> {
  String _text = '';

  // What following does for this team. Out of sight until the team is followed.
  Widget _options(Store s, TeamRef t) {
    final o = s.followOptions(t.key);
    if (o == null) return const SizedBox.shrink();
    Widget option(String label, String name) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: ts(13, c: Ink0.dim)),
        Transform.scale(
          scale: 0.7,
          child: Switch(value: o[name] == 1, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, onChanged: (v) => s.setFollowOption(t.key, name, v)),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(left: 48, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [option('Remind me', 'remind'), option('Alerts', 'alerts'), option('Record', 'record')],
      ),
    );
  }

  Widget _row(Store s, TeamRef t, Set<String> mine) {
    final on = mine.contains(t.key);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          TeamCrest(t.logo, t.name, short: t.short, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.name, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                Text(t.league, style: ts(12.5, c: Ink0.faint)),
              ],
            ),
          ),
          Tag(on ? 'Following' : 'Follow', on: on, icon: on ? Icons.star_rounded : Icons.star_outline_rounded, onTap: () => s.toggleFollow(t.key)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final mine = s.followed;
    final liked = s.favoriteSports;
    final list = _text.trim().isEmpty ? s.followedTeams() : s.findTeams(_text);
    return Dialog(
      child: SizedBox(
        width: 470,
        height: 600,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your favorites', style: ts(22, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Your sports, teams and players come first on Sports and Home.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 14),
              TvField(
                child: TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _text = v),
                  style: ts(15),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded, size: 19), hintText: 'Find a team or player', isDense: true),
                ),
              ),
              const SizedBox(height: 14),
              Strip0(
                wheel: false,
                child: Row(
                  children: [
                    for (final sport in [...liked, ...sports.where((x) => !liked.contains(x)), ...unscheduledSports.where((x) => !liked.contains(x))])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Tag(sport, icon: liked.contains(sport) ? Icons.star_rounded : Icons.star_outline_rounded, on: liked.contains(sport), onTap: () => s.toggleFavoriteSport(sport)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text(_text.trim().isEmpty ? 'Search for a team or player to follow.' : 'Nobody by that name on the schedule.', style: ts(14.5, c: Ink0.dim)))
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [_row(s, list[i], mine), if (mine.contains(list[i].key)) _options(s, list[i])],
                        ),
                      ),
              ),
              Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Done', style: ts(14.5, w: FontWeight.w500, c: context.accent)))),
            ],
          ),
        ),
      ),
    );
  }
}

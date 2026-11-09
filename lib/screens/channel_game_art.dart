import 'package:flutter/material.dart';

import '../core/data/channel_game_data.dart';
import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';

/// A channel's picture on a wide tile: the two teams' crests on their colours
/// when its title names a game, as the Sports cards show them, else the guide's
/// picture of the programme on now, else its logo.
class ChannelArt extends StatelessWidget {
  const ChannelArt(this.row, this.text, {super.key, this.logo = 72});
  final Row0 row;

  /// What names the game: the programme on now and the channel's name.
  final String text;
  final double logo;

  @override
  Widget build(BuildContext context) {
    final g = context.storeOnce.gameNamed(text);
    final plate = LogoPlate((row['logo'] ?? row['show_logo']) as String?, '${row['title']}', logo: logo);
    if (g == null) {
      // The guide's picture of what is on now, else the channel's logo.
      final shot = row['now_icon'] as String?;
      return shot == null ? plate : Art(shot, cache: 640, fit: BoxFit.cover, fallback: plate);
    }
    // The sides in the order the Sports cards have them.
    final (a, b) = sidesInOrder(g);
    String name(String side) => '${g[side] ?? ''}';
    Widget crest(String side) => TeamCrest(g['${side}_logo'] as String?, name(side), short: g['${side}_short'] as String?, size: logo * 0.8);
    return TeamSplit(left: teamColor(g['${a}_color'] as String?, name(a)), right: teamColor(g['${b}_color'] as String?, name(b)), leftCrest: crest(a), rightCrest: crest(b), height: double.infinity);
  }
}

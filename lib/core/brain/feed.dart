import 'scores.dart';

/// The order feeds show in: the owner's picks first, in their order (whatever the quality, the language or
/// what was watched here: the owner, 2026-12-02), then the rest by rank.
int feedOrder(Feed x, Feed y) {
  if (x.own != y.own) return x.own ? -1 : 1;
  final a = x.pick, b = y.pick;
  if (a != null || b != null) {
    if (a == null) return 1;
    if (b == null) return -1;
    if (a != b) return a.compareTo(b);
  }
  return y.rank.compareTo(x.rank);
}

/// [list] with the owner's picks moved to the front, in their order; the rest keep theirs.
List<Feed> picksFirst(List<Feed> list) {
  final picks = [for (final f in list) if (f.pick != null) f]..sort((x, y) => x.pick!.compareTo(y.pick!));
  if (picks.isEmpty) return list;
  return [...picks, for (final f in list) if (f.pick == null) f];
}

class Feed {
  Feed(this.id, this.title, this.logo, this.quality, this.score, this.why);
  final String id;
  final String title;
  final String? logo;
  final String? quality;
  int score;
  String why;

  /// Moves a feed up the list without touching how sure the match is, which
  /// decides what may record on its own.
  int lift = 0;
  int get rank => score + lift;

  /// Where the owner put this channel for the competition on the phone or the TV ("Your pick"), 0 first;
  /// null when it is not one of theirs. A pick comes before every other feed, in the owner's order.
  int? pick;

  /// The channel is named for this very game, both sides in its name: THIS GAME on the game's page.
  bool own = false;

  String get certainty => score >= Score.sure ? 'Sure match' : (score >= Score.likely ? 'Likely' : 'Worth a try');
}

/// The channels named for the game itself first, then the owner's and the rest, each in its order (the owner,
/// 2026-12-26: the ones put by hand played before THIS GAME's). Nothing is taken out.
List<Feed> gameFirst(List<Feed> list) => [for (final f in list) if (f.own) f, for (final f in list) if (!f.own) f];

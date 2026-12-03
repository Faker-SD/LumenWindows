/// Every match weight lives here, so tuning the brain touches one file.
class Score {
  static const eventBoth = 95;
  static const guideBoth = 90;
  static const guideLeagueOnNetwork = 82;
  static const network = 70;
  static const eventOne = 62;
  static const guideOne = 58;

  /// The guide shows the game's competition on that channel while it is on.
  static const guideLeague = 52;
  static const eventName = 78;
  static const guideEvent = 74;
  static const guideSport = 66;
  static const sportChannel = 56;

  /// Lumen's: a team's own channel ("MLS Houston Dynamo FC"), right after a channel named for the game
  /// itself, before the rest (the owner's pick of how feeds read, 2026-12-02).
  static const teamChannel = 93;

  /// Lumen's: one of the competition's usual channels in the first country tier; each tier after, [usualStep] less.
  static const usualChannel = 68; // under [network]: the game's own broadcaster comes first
  static const usualStep = 3;

  /// Lumen's: a channel the owner put first for this competition on the phone or the TV, above all else,
  /// in the owner's order ([pickStep] less for each one before it).
  static const yourPick = 200;
  static const pickStep = 4;

  /// Lumen's: a channel the owner pinned to this competition, or to the whole sport.
  static const pinLeague = 150;
  static const pinSport = 140;

  static const perQualityRank = 2;
  static const watchedBefore = 3;
  static const perVote = 12;
  static const votedWrong = -100;

  // These only reorder feeds, through Feed.lift. They are large on purpose: a
  // feed in your language or your local station is the one you came for.
  static const feedLanguage = 40;
  static const homeArea = 30;

  static const sure = 85;
  static const likely = 65;

  static const fuzzyMaxEdits = 2;
  static const linkTokenMatch = 75;
}

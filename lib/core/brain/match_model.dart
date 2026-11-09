// What the match centre knows about one game, and the Hide scores rule.
//
// Plain classes, so a parsed reply can come back from another isolate. Sides are
// always the strings 'away' and 'home', as in the `game` table.

/// One line of the timeline.
class Moment {
  const Moment({required this.when, required this.title, this.kind = 'score', this.who, this.note, this.side, this.score, this.period, this.clock});
  final String when;
  final String title;

  /// The quarter, period or half inning it came in, such as 2nd quarter, for a
  /// list read period by period. [clock] is the time within it.
  final String? period;
  final String? clock;

  /// 'score', 'yellow', 'red', 'miss', 'sub' or 'other'.
  final String kind;
  final String? who;
  final String? note;
  final String? side;

  /// The score after this moment, away first, as the board shows it.
  final String? score;
}

class Player {
  const Player(this.name, {this.jersey, this.position, this.id, this.place, this.off, this.on, this.yellow = false, this.red = false, this.goals = 0});
  final String name;
  final String? jersey;
  final String? position;

  /// The feed's id for the player, which names their photo.
  final String? id;

  /// Where the player starts in the formation, 1 for the keeper.
  final int? place;

  /// The minutes they went off or came on, such as 68'.
  final String? off;
  final String? on;
  final bool yellow;
  final bool red;
  final int goals;

  /// The player with nothing that happened in the game, for Hide scores.
  Player get plain => Player(name, jersey: jersey, position: position, id: id, place: place);
}

/// Who played and where. Substitutions, cards and goals ride on each player,
/// and [plain] drops them, so with Hide scores a lineup gives nothing away.
class Lineup {
  const Lineup({required this.side, required this.team, required this.starters, this.bench = const [], this.formation, this.color});
  final String side;
  final String team;
  final String? formation;
  final List<Player> starters;
  final List<Player> bench;

  /// The team's color from the feed, as hex such as ff5900.
  final String? color;

  Lineup get plain => Lineup(side: side, team: team, formation: formation, color: color, starters: [for (final p in starters) p.plain], bench: [for (final p in bench) p.plain]);
}

/// Something that pushed one side forward at a minute of the game: a goal, a
/// shot on target, another shot, or a corner. Momentum is drawn from these.
class Beat {
  const Beat(this.minute, this.side, this.kind);
  final double minute;
  final String side;

  /// goal, onTarget, shot or corner.
  final String kind;
}

/// A stat for both teams. [awayShare] sizes the bar, from 0 to 1.
class StatPair {
  const StatPair(this.label, this.away, this.home, this.awayShare, {this.fewer = false});
  final String label;
  final String away;
  final String home;
  final double awayShare;

  /// Less is better, as with turnovers, so the smaller number is the one marked.
  final bool fewer;
}

class PlayerRow {
  const PlayerRow(this.name, this.values, {this.starter = false, this.position, this.note});
  final String name;
  final List<String> values;
  final bool starter;
  final String? position;

  /// Why a player has no numbers, such as Did not play.
  final String? note;
}

class PlayerTable {
  const PlayerTable({required this.side, required this.title, required this.columns, required this.rows, this.totals, this.split = false});
  final String side;
  final String title;

  /// In the order they are worth showing. A narrow screen keeps the first ones.
  final List<String> columns;
  final List<PlayerRow> rows;

  /// The team's line under the players, when the feed gives one.
  final List<String>? totals;

  /// Starters first, then the bench, each under its own heading.
  final bool split;
}

/// One team's line in a line score: each period's points, then its totals.
class LineRow {
  const LineRow({required this.side, required this.team, required this.periods, required this.totals});
  final String side;
  final String team;
  final List<String> periods;
  final List<String> totals;
}

/// Scoring by quarter, period or inning. Baseball's totals are runs, hits and
/// errors; other sports have one total.
class LineScore {
  const LineScore({required this.heads, required this.totalHeads, required this.rows, this.title = 'Scoring by period'});

  /// Such as Scoring by quarter.
  final String title;
  final List<String> heads;
  final List<String> totalHeads;
  final List<LineRow> rows;
}

class Leader {
  const Leader({required this.side, required this.category, required this.name, required this.value});
  final String side;
  final String category;
  final String name;
  final String value;
}

class StandingRow {
  const StandingRow({required this.rank, required this.team, required this.values, this.logo, this.mine = false});
  final int rank;
  final String team;
  final String? logo;
  final List<String> values;

  /// One of the teams in this game.
  final bool mine;
}

class StandingGroup {
  const StandingGroup({required this.title, required this.columns, required this.rows});
  final String title;
  final List<String> columns;
  final List<StandingRow> rows;
}

/// A past game, with the score from this team's side.
class FormGame {
  const FormGame({required this.id, required this.result, required this.opponent, required this.home, this.score, this.at});
  final String id;
  final String result;
  final String opponent;
  final bool home;
  final String? score;
  final int? at;
}

class TeamForm {
  const TeamForm({required this.side, required this.team, required this.games});
  final String side;
  final String team;
  final List<FormGame> games;
}

class Meeting {
  const Meeting({required this.id, required this.away, required this.home, required this.awayScore, required this.homeScore, this.at});
  final String id;
  final String away;
  final String home;
  final String awayScore;
  final String homeScore;
  final int? at;
}

class BoardRow {
  const BoardRow({required this.pos, required this.name, this.logo, this.total, this.today, this.thru});
  final String pos;
  final String name;
  final String? logo;
  final String? total;
  final String? today;
  final String? thru;
}

/// A golf leaderboard or a racing order.
class Leaderboard {
  const Leaderboard({required this.title, required this.rows, this.earlier = false});
  final String title;
  final List<BoardRow> rows;

  /// From an earlier session of the weekend, not the one this page is about.
  final bool earlier;
}

class MatchData {
  const MatchData({
    required this.id,
    this.state,
    this.moments = const [],
    this.momentsTitle = 'Key moments',
    this.lineups = const [],
    this.stats = const [],
    this.statsTitle = 'Team stats',
    this.tables = const [],
    this.box = const [],
    this.line,
    this.leaders = const [],
    this.winHome = const [],
    this.standings = const [],
    this.form = const [],
    this.meetings = const [],
    this.series,
    this.board,
    this.records = const {},
    this.ranks = const {},
    this.beats = const [],
    this.hidden = false,
  });

  /// The feed's id for this game.
  final String id;

  /// 'pre', 'in' or 'post', from the reply itself. It can be newer than the row.
  final String? state;
  final List<Moment> moments;
  final String momentsTitle;
  final List<Lineup> lineups;
  final List<StatPair> stats;
  final String statsTitle;
  final List<PlayerTable> tables;

  /// Every player's line, team by team, as a box score has it.
  final List<PlayerTable> box;

  /// Scoring by quarter, period or inning.
  final LineScore? line;
  final List<Leader> leaders;

  /// The home side's chance of winning over the game, from 0 to 1.
  final List<double> winHome;
  final List<StandingGroup> standings;
  final List<TeamForm> form;
  final List<Meeting> meetings;
  final String? series;
  final Leaderboard? board;

  /// A fighter's record by side.
  final Map<String, String> records;

  /// World rankings by player name.
  final Map<String, int> ranks;

  /// What each side did through the game, for the momentum chart.
  final List<Beat> beats;

  /// Something was held back by Hide scores.
  final bool hidden;

  bool get isEmpty =>
      moments.isEmpty && lineups.isEmpty && stats.isEmpty && tables.isEmpty && box.isEmpty && line == null && leaders.isEmpty && winHome.isEmpty && standings.isEmpty && form.isEmpty && meetings.isEmpty && board == null && records.isEmpty && ranks.isEmpty;

  /// What may be shown. This is the only way data reaches the screen. It builds
  /// a new object from named fields, so a section added later stays out until it
  /// is listed here.
  ///
  /// [hide] covers this game, and ends when the user reveals its score. [hideOthers]
  /// covers other results, like an earlier session, and stays on after that.
  /// A row can lag the feed, so either one saying the game began is enough.
  MatchData shown({required bool hide, required bool hideOthers, required String? rowState}) {
    bool began(String? s) => s == 'in' || s == 'post';
    final conceal = hide && (began(rowState) || began(state));
    final dropBoard = board != null && (conceal || (hideOthers && board!.earlier));
    if (!conceal && !dropBoard) return this;
    final held = dropBoard || moments.isNotEmpty || beats.isNotEmpty || stats.isNotEmpty || tables.isNotEmpty || box.isNotEmpty || line != null || leaders.isNotEmpty || winHome.isNotEmpty || standings.isNotEmpty;
    return MatchData(
      id: id,
      state: state,
      momentsTitle: momentsTitle,
      statsTitle: statsTitle,
      lineups: conceal ? [for (final l in lineups) l.plain] : lineups,
      ranks: ranks,
      moments: conceal ? const [] : moments,
      beats: conceal ? const [] : beats,
      stats: conceal ? const [] : stats,
      tables: conceal ? const [] : tables,
      box: conceal ? const [] : box,
      line: conceal ? null : line,
      leaders: conceal ? const [] : leaders,
      winHome: conceal ? const [] : winHome,
      standings: conceal ? const [] : standings,
      records: conceal ? const {} : records,
      series: conceal ? null : series,
      // A team's form and head to head can include this very game.
      form: conceal ? [for (final t in form) TeamForm(side: t.side, team: t.team, games: t.games.where((g) => g.id != id).toList())] : form,
      meetings: conceal ? meetings.where((m) => m.id != id).toList() : meetings,
      board: dropBoard ? null : board,
      hidden: held,
    );
  }
}
